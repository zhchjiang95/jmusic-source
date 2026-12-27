//! 变速不变调音频源（纯 Rust 内置 WSOLA 算法，零外部依赖）
//!
//! 包装任意 `rodio::Source<Item = i16>`，通过 WSOLA（Waveform Similarity Overlap-Add）
//! 在改变播放速度的同时保持原始音调不变：
//! - 1.0x 原速时直通输出，零音质损耗、零额外 CPU 开销；
//! - 变速时（0.5x ~ 2.0x）实时通过 WSOLA 伸缩时长，保持采样率与音调不变；
//! - 原速与变速之间切换时通过 Hann 窗互补叠加无缝过渡，消除咔哒声与音量凹陷；
//! - 搜索阶段采用粗搜 + 精搜两阶段归一化互相关，兼顾音质与低 CPU 占用。

use std::f32::consts::PI;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;
use std::time::Duration;

use rodio::Source;

use super::spectrum::SpectrumAnalyzer;

/// 视为 1.0x 原速的容差阈值
const UNITY_EPSILON: f32 = 0.001;

/// 避免归一化互相关除以零的小常量
const CORR_EPSILON: f32 = 1e-9;

/// 粗搜索步长（帧）
const COARSE_STEP: usize = 4;

/// 播放速度最小/最大值
pub const MIN_SPEED: f32 = 0.5;
pub const MAX_SPEED: f32 = 2.0;

/// 内部处理模式
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Mode {
    /// 原速直通模式（零损耗、零延迟）
    Bypass,
    /// WSOLA 变速不变调模式
    Stretching,
    /// 从变速切回原速时，平滑排空 WSOLA 内部剩余缓冲并交叉淡化回直通
    DrainingToBypass,
}

/// 纯 Rust 流式 WSOLA 变速不变调核心处理器（交错 `f32` 帧）
struct WsolaStretcher {
    channels: usize,
    tempo: f32,

    /// 单次合成步长（帧数，同时也是重叠长度）
    hop: usize,
    /// Hann 窗完整帧长（`2 * hop`）
    frame: usize,
    /// 波形相似度搜索半宽（帧数）
    search: usize,
    /// 周期 Hann 窗（长度 `2 * hop`，50% 重叠之和恒等于 1.0）
    window: Box<[f32]>,

    /// 已喂入的交错输入采样缓冲，覆盖绝对帧范围 `[origin, origin + input.len()/channels)`
    input: Vec<f32>,
    origin: usize,

    /// 是否已输出首帧
    primed: bool,
    /// 是否处于排空尾部模式
    draining: bool,
    /// 下一帧的理论分析起始帧号
    ideal: f64,
    /// 上一帧实际选中的源起始帧号
    last_src: usize,
    /// 上一帧后半段加窗后的开放尾缓冲（长度 `hop * channels`）
    accum: Box<[f32]>,
}

impl WsolaStretcher {
    fn new(sample_rate: u32, channels: u16, hop_ms: f32, search_ms: f32) -> Self {
        let sr = sample_rate.max(1) as f32;
        let ch = channels.max(1) as usize;
        let hop = ((sr * hop_ms / 1000.0).round() as usize).max(1);
        let frame = hop * 2;
        let search = ((sr * search_ms / 1000.0).round() as usize).max(1);
        let window: Vec<f32> = (0..frame)
            .map(|i| 0.5 - 0.5 * (2.0 * PI * i as f32 / frame as f32).cos())
            .collect();

        Self {
            channels: ch,
            tempo: 1.0,
            hop,
            frame,
            search,
            window: window.into_boxed_slice(),
            input: Vec::new(),
            origin: 0,
            primed: false,
            draining: false,
            ideal: 0.0,
            last_src: 0,
            accum: vec![0.0; hop * ch].into_boxed_slice(),
        }
    }

    #[inline]
    fn hop_samples(&self) -> usize {
        self.hop * self.channels
    }

    #[inline]
    fn hann_rise(&self) -> &[f32] {
        &self.window[..self.hop]
    }

    #[inline]
    fn set_tempo(&mut self, tempo: f32) {
        if tempo.is_finite() && tempo > 0.0 {
            self.tempo = tempo.clamp(MIN_SPEED, MAX_SPEED);
        }
    }

    #[inline]
    fn set_draining(&mut self) {
        self.draining = true;
    }

    #[inline]
    fn is_draining(&self) -> bool {
        self.draining
    }

    fn reset(&mut self) {
        self.input.clear();
        self.origin = 0;
        self.primed = false;
        self.draining = false;
        self.ideal = 0.0;
        self.last_src = 0;
        self.accum.fill(0.0);
    }

    #[inline]
    fn push(&mut self, samples: &[f32]) {
        self.input.extend_from_slice(samples);
    }

    #[inline]
    fn avail_end(&self) -> usize {
        self.origin + self.input.len() / self.channels
    }

    #[inline]
    fn analysis_hop(&self) -> f64 {
        self.hop as f64 * self.tempo as f64
    }

    /// 尝试产出恰好一个 hop 的交错采样写入 `out`（`out.len()` 须等于 `hop_samples()`）。
    /// 返回实际写入的采样数（`0` 表示当前输入不足或已完全排空）。
    fn pull_one_hop(&mut self, out: &mut [f32]) -> usize {
        let written = self.step(out);
        if written > 0 {
            return written;
        }
        // 排空模式下已无法再执行完整步进时，吐出最后一帧尾窗并复位
        if self.draining {
            if self.primed {
                let len = self.hop_samples();
                out[..len].copy_from_slice(&self.accum[..len]);
                self.reset();
                return len;
            }
            self.draining = false;
        }
        0
    }

    /// 计算候选片段与参考片段之间的归一化互相关得分（支持按帧降采样步长）
    #[inline]
    fn correlation_score(
        cand: &[f32],
        target: &[f32],
        target_energy: f32,
        channels: usize,
        frame_step: usize,
    ) -> f32 {
        let mut dot = 0.0f32;
        let mut cand_energy_sq = 0.0f32;
        let hop_frames = target.len() / channels;
        let mut f = 0;
        while f < hop_frames {
            let base = f * channels;
            for c in 0..channels {
                let cs = cand[base + c];
                let ts = target[base + c];
                dot += cs * ts;
                cand_energy_sq += cs * cs;
            }
            f += frame_step;
        }
        dot / (cand_energy_sq.sqrt() * target_energy + CORR_EPSILON)
    }

    /// 执行一步 WSOLA 合成，写入 `out[..hop_samples()]`
    fn step(&mut self, out: &mut [f32]) -> usize {
        let ch = self.channels;
        let hop = self.hop;
        let hop_samples = self.hop_samples();
        let frame = self.frame;
        let avail_end = self.avail_end();
        let origin = self.origin;

        // 首帧初始化
        if !self.primed {
            if origin + frame > avail_end {
                return 0;
            }
            let first = &self.input[0..hop_samples];
            let second = &self.input[hop_samples..hop_samples * 2];
            for (i, &w) in self.window[..hop].iter().enumerate() {
                let base = i * ch;
                for c in 0..ch {
                    out[base + c] = first[base + c] * w;
                }
            }
            for (i, &w) in self.window[hop..frame].iter().enumerate() {
                let base = i * ch;
                for c in 0..ch {
                    self.accum[base + c] = second[base + c] * w;
                }
            }
            self.last_src = origin;
            self.ideal = origin as f64 + self.analysis_hop();
            self.primed = true;
            self.compact();
            return hop_samples;
        }

        let base = self.ideal.round() as i64;
        let cmin = origin as i64;
        let cmax = avail_end as i64 - frame as i64;
        let target = self.last_src + hop;

        let needed_end = (base + self.search as i64 + frame as i64).max((target + hop) as i64);
        if !self.draining && needed_end > avail_end as i64 {
            return 0;
        }
        if cmax < cmin || target + hop > avail_end {
            return 0;
        }

        let lo = (base - self.search as i64).max(cmin) as usize;
        let hi = (base + self.search as i64).min(cmax) as usize;
        if hi < lo {
            return 0;
        }

        let target_offset = (target - origin) * ch;
        let target_slice = &self.input[target_offset..target_offset + hop_samples];

        // 阶段一：粗搜索（步长 COARSE_STEP，兼顾候选步进与采样步进）
        let mut coarse_target_energy_sq = 0.0f32;
        let mut f = 0;
        while f < hop {
            let b = f * ch;
            for c in 0..ch {
                let ts = target_slice[b + c];
                coarse_target_energy_sq += ts * ts;
            }
            f += COARSE_STEP;
        }
        let coarse_target_energy = coarse_target_energy_sq.sqrt();

        let mut best_coarse = lo;
        let mut best_coarse_score = f32::NEG_INFINITY;
        let mut cand = lo;
        while cand <= hi {
            let off = (cand - origin) * ch;
            let cand_slice = &self.input[off..off + hop_samples];
            let score = Self::correlation_score(
                cand_slice,
                target_slice,
                coarse_target_energy,
                ch,
                COARSE_STEP,
            );
            if score > best_coarse_score {
                best_coarse_score = score;
                best_coarse = cand;
            }
            cand += COARSE_STEP;
        }

        // 阶段二：在粗搜最佳位置邻域内逐帧全精度精搜
        let fine_lo = best_coarse.saturating_sub(COARSE_STEP).max(lo);
        let fine_hi = (best_coarse + COARSE_STEP).min(hi);
        let full_target_energy = target_slice.iter().map(|&x| x * x).sum::<f32>().sqrt();

        let mut best = fine_lo;
        let mut best_score = f32::NEG_INFINITY;
        for c_idx in fine_lo..=fine_hi {
            let off = (c_idx - origin) * ch;
            let cand_slice = &self.input[off..off + hop_samples];
            let score = Self::correlation_score(cand_slice, target_slice, full_target_energy, ch, 1);
            if score > best_score {
                best_score = score;
                best = c_idx;
            }
        }

        // 将最佳匹配帧的前半段与旧尾窗重叠相加输出，后半段存为新尾窗
        let src = best;
        let src_offset = (src - origin) * ch;
        let src_first = &self.input[src_offset..src_offset + hop_samples];
        let src_second = &self.input[src_offset + hop_samples..src_offset + hop_samples * 2];

        for (i, &w) in self.window[..hop].iter().enumerate() {
            let b = i * ch;
            for c in 0..ch {
                out[b + c] = self.accum[b + c] + src_first[b + c] * w;
            }
        }
        for (i, &w) in self.window[hop..frame].iter().enumerate() {
            let b = i * ch;
            for c in 0..ch {
                self.accum[b + c] = src_second[b + c] * w;
            }
        }

        self.last_src = src;
        self.ideal += self.analysis_hop();
        self.compact();
        hop_samples
    }

    /// 批量清理已不再需要的历史输入，均摊 O(1) 内存开销
    fn compact(&mut self) {
        let next_cand_lo = (self.ideal.round() as i64 - self.search as i64).max(0) as usize;
        let keep_from = self.last_src.min(next_cand_lo);
        if keep_from > self.origin + (1 << 15) {
            let drop_samples = (keep_from - self.origin) * self.channels;
            self.input.drain(0..drop_samples);
            self.origin = keep_from;
        }
    }
}

/// 变速不变调音频源包装器
pub struct PitchPreservingSource<S>
where
    S: Source<Item = i16>,
{
    inner: S,
    sample_rate: u32,
    channels: u16,
    /// 共享目标速度（以 `f32::to_bits()` 原子存储，支持无锁实时更新）
    speed_bits: Arc<AtomicU32>,
    /// WSOLA 核心处理器
    stretcher: WsolaStretcher,
    /// 单个 hop 的交错采样数（`hop * channels`）
    hop_samples: usize,
    /// 当前工作模式
    mode: Mode,
    /// 是否刚进入 Stretching 模式（首帧需补齐直通分量以无缝衔接）
    just_entered_stretch: bool,
    /// 刚进入 Stretching 模式时暂存的原始样本，用于首帧无缝补偿及超短音频兜底
    entry_raw_f32: Vec<f32>,
    /// 上游音频源是否已到达 EOF
    inner_eof: bool,
    /// 临时单 hop `f32` 输出缓冲
    pull_buf: Vec<f32>,
    /// 临时读入缓冲（用于向上游读取原始样本）
    read_buf_f32: Vec<f32>,
    /// 当前待输出的 `i16` 采样缓冲
    out_buf: Vec<i16>,
    /// 当前在 `out_buf` 中的读取游标
    out_pos: usize,
    /// 频谱分析器（接收变速后的实际输出 PCM，确保频谱动画与听感完全同步）
    analyzer: Option<Arc<SpectrumAnalyzer>>,
}

impl<S> PitchPreservingSource<S>
where
    S: Source<Item = i16>,
{
    /// 包装上游音频源并绑定共享速度控制原子变量
    pub fn new(inner: S, speed_bits: Arc<AtomicU32>) -> Self {
        let sample_rate = inner.sample_rate().max(1);
        let channels = inner.channels().max(1);

        // 音乐场景选用 20ms hop（40ms Hann 窗）与 12ms 波形相似度搜索窗口，
        // 在保证低延迟实时响应的同时兼顾音乐与人声的自然度。
        let stretcher = WsolaStretcher::new(sample_rate, channels, 20.0, 12.0);
        let hop_samples = stretcher.hop_samples();

        Self {
            inner,
            sample_rate,
            channels,
            speed_bits,
            stretcher,
            hop_samples,
            mode: Mode::Bypass,
            just_entered_stretch: false,
            entry_raw_f32: Vec::new(),
            inner_eof: false,
            pull_buf: vec![0.0; hop_samples],
            read_buf_f32: Vec::with_capacity(hop_samples),
            out_buf: Vec::with_capacity(hop_samples),
            out_pos: 0,
            analyzer: None,
        }
    }

    /// 附加频谱分析器（推送变速后的实际播放 PCM）
    pub fn with_analyzer(mut self, analyzer: Arc<SpectrumAnalyzer>) -> Self {
        analyzer.set_sample_rate(self.sample_rate);
        self.analyzer = Some(analyzer);
        self
    }

    /// 读取当前目标播放速度（限制在合法范围内）
    #[inline]
    fn current_speed(&self) -> f32 {
        let raw = f32::from_bits(self.speed_bits.load(Ordering::Relaxed));
        if raw.is_finite() && raw > 0.0 {
            raw.clamp(MIN_SPEED, MAX_SPEED)
        } else {
            1.0
        }
    }

    /// 判断速度是否可视为 1.0x 原速
    #[inline]
    fn is_unity(speed: f32) -> bool {
        (speed - 1.0).abs() < UNITY_EPSILON
    }

    /// 将当前输出块推送给频谱分析器
    #[inline]
    fn flush_to_analyzer(&self) {
        if let Some(ref analyzer) = self.analyzer {
            if !self.out_buf.is_empty() {
                analyzer.push_interleaved_i16(&self.out_buf, self.channels);
            }
        }
    }

    /// 将 `f32` 采样切片转换为 `i16` 并写入 `out_buf`（带饱和限幅防止叠加爆音）
    #[inline]
    fn write_f32_to_out(&mut self, src: &[f32]) {
        self.out_buf.clear();
        self.out_pos = 0;
        self.out_buf.extend(src.iter().map(|&s| {
            (s * 32768.0)
                .round()
                .clamp(i16::MIN as f32, i16::MAX as f32) as i16
        }));
        self.flush_to_analyzer();
    }

    /// 从上游读取最多 `max_samples` 个交错采样并转为 `f32`（保证按声道对齐）
    /// 返回实际读取到的 `f32` 采样数；若上游已耗尽，会置位 `inner_eof = true`。
    fn read_inner_f32(&mut self, max_samples: usize) -> usize {
        self.read_buf_f32.clear();
        if self.inner_eof {
            return 0;
        }
        let ch = self.channels as usize;
        let target = max_samples - (max_samples % ch);
        for _ in 0..target {
            match self.inner.next() {
                Some(s) => self.read_buf_f32.push(s as f32 / 32768.0),
                None => {
                    self.inner_eof = true;
                    break;
                }
            }
        }
        // 若 EOF 时剩余采样不足一整帧，补零对齐声道边界
        let rem = self.read_buf_f32.len() % ch;
        if rem != 0 {
            self.read_buf_f32
                .resize(self.read_buf_f32.len() + (ch - rem), 0.0);
        }
        self.read_buf_f32.len()
    }

    /// 填充下一块待输出的 `i16` 采样到 `out_buf`；返回 `false` 表示已完全播完
    fn fill_next_block(&mut self) -> bool {
        loop {
            match self.mode {
                Mode::Bypass => {
                    let speed = self.current_speed();
                    if !Self::is_unity(speed) && !self.inner_eof {
                        // 从原速切入变速：重置 WSOLA 并标记首帧无缝衔接
                        self.stretcher.reset();
                        self.stretcher.set_tempo(speed);
                        self.mode = Mode::Stretching;
                        self.just_entered_stretch = true;
                        self.entry_raw_f32.clear();
                        continue;
                    }

                    // 原速直通：直接从上游搬运一块原始 i16 采样
                    self.out_buf.clear();
                    self.out_pos = 0;
                    if self.inner_eof {
                        return false;
                    }
                    for _ in 0..self.hop_samples {
                        match self.inner.next() {
                            Some(s) => self.out_buf.push(s),
                            None => {
                                self.inner_eof = true;
                                break;
                            }
                        }
                    }
                    if self.out_buf.is_empty() {
                        return false;
                    }
                    self.flush_to_analyzer();
                    return true;
                }

                Mode::Stretching => {
                    let speed = self.current_speed();
                    if Self::is_unity(speed) {
                        // 速度调回 1.0x：按 1.0x 排空内部已有缓冲，再平滑淡回直通模式
                        self.stretcher.set_tempo(1.0);
                        self.stretcher.set_draining();
                        self.mode = Mode::DrainingToBypass;
                        continue;
                    }

                    self.stretcher.set_tempo(speed);
                    let written = self.stretcher.pull_one_hop(&mut self.pull_buf);

                    if written > 0 {
                        if self.just_entered_stretch {
                            // WSOLA 首帧输出为 input[0..hop] * hann_rise，
                            // 叠加 input[0..hop] * (1 - hann_rise) 后严格还原原波形，
                            // 实现从原速直通切入变速的零咔哒、零音量凹陷过渡。
                            let ch = self.channels as usize;
                            let hann_rise = self.stretcher.hann_rise();
                            let frames = (written / ch).min(hann_rise.len());
                            if self.entry_raw_f32.len() >= frames * ch {
                                for i in 0..frames {
                                    let comp = 1.0 - hann_rise[i];
                                    let base = i * ch;
                                    for c in 0..ch {
                                        self.pull_buf[base + c] +=
                                            self.entry_raw_f32[base + c] * comp;
                                    }
                                }
                            }
                            self.entry_raw_f32.clear();
                            self.just_entered_stretch = false;
                        }

                        self.out_buf.clear();
                        self.out_pos = 0;
                        self.out_buf.extend(self.pull_buf[..written].iter().map(|&s| {
                            (s * 32768.0)
                                .round()
                                .clamp(i16::MIN as f32, i16::MAX as f32) as i16
                        }));
                        self.flush_to_analyzer();
                        return true;
                    }

                    // 当前输入不足：继续从上游读取并喂入 WSOLA
                    if !self.inner_eof {
                        let read = self.read_inner_f32(self.hop_samples);
                        if read > 0 {
                            if self.just_entered_stretch
                                && self.entry_raw_f32.len() < self.hop_samples * 2
                            {
                                self.entry_raw_f32
                                    .extend_from_slice(&self.read_buf_f32[..read]);
                            }
                            self.stretcher.push(&self.read_buf_f32[..read]);
                        }
                        if self.inner_eof {
                            self.stretcher.set_draining();
                        }
                        continue;
                    }

                    // 上游已 EOF 且 WSOLA 也排空完毕
                    // 兜底：若音频过短（不足一帧）导致 WSOLA 未曾产出，直接输出已读原始样本
                    if self.just_entered_stretch && !self.entry_raw_f32.is_empty() {
                        self.just_entered_stretch = false;
                        let raw = std::mem::take(&mut self.entry_raw_f32);
                        self.write_f32_to_out(&raw);
                        return true;
                    }
                    return false;
                }

                Mode::DrainingToBypass => {
                    let written = self.stretcher.pull_one_hop(&mut self.pull_buf);
                    if written > 0 {
                        let is_final_tail = !self.stretcher.is_draining();
                        if is_final_tail {
                            // 最后一块是 WSOLA 的 accum 尾窗（已乘 Hann 下降沿 1.0 -> 0.0）。
                            // 读取上游下一块乘以 Hann 上升沿（0.0 -> 1.0）叠加，无缝回到直通模式。
                            let read = self.read_inner_f32(written);
                            if read > 0 {
                                let ch = self.channels as usize;
                                let hann_rise = self.stretcher.hann_rise();
                                let frames = (read / ch).min(hann_rise.len());
                                for i in 0..frames {
                                    let w = hann_rise[i];
                                    let base = i * ch;
                                    for c in 0..ch {
                                        self.pull_buf[base + c] +=
                                            self.read_buf_f32[base + c] * w;
                                    }
                                }
                            }
                            self.mode = Mode::Bypass;
                            self.just_entered_stretch = false;
                            self.entry_raw_f32.clear();
                        }

                        self.out_buf.clear();
                        self.out_pos = 0;
                        self.out_buf.extend(self.pull_buf[..written].iter().map(|&s| {
                            (s * 32768.0)
                                .round()
                                .clamp(i16::MIN as f32, i16::MAX as f32) as i16
                        }));
                        self.flush_to_analyzer();
                        return true;
                    }

                    // 未 primed 时即切回原速：若暂存有已读数据则先吐出，再回直通模式
                    self.stretcher.reset();
                    self.mode = Mode::Bypass;
                    self.just_entered_stretch = false;
                    if !self.entry_raw_f32.is_empty() {
                        let raw = std::mem::take(&mut self.entry_raw_f32);
                        self.write_f32_to_out(&raw);
                        return true;
                    }
                    continue;
                }
            }
        }
    }
}

impl<S> Iterator for PitchPreservingSource<S>
where
    S: Source<Item = i16>,
{
    type Item = i16;

    fn next(&mut self) -> Option<i16> {
        if self.out_pos >= self.out_buf.len() {
            if !self.fill_next_block() {
                return None;
            }
        }
        let sample = self.out_buf[self.out_pos];
        self.out_pos += 1;
        Some(sample)
    }
}

impl<S> Source for PitchPreservingSource<S>
where
    S: Source<Item = i16>,
{
    fn current_frame_len(&self) -> Option<usize> {
        if self.out_pos < self.out_buf.len() {
            Some(self.out_buf.len() - self.out_pos)
        } else {
            None
        }
    }

    fn channels(&self) -> u16 {
        self.channels
    }

    fn sample_rate(&self) -> u32 {
        self.sample_rate
    }

    fn total_duration(&self) -> Option<Duration> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::TAU;

    /// 测试用正弦波音频源（立体声）
    struct SineSource {
        sample_rate: u32,
        channels: u16,
        freq: f32,
        total_frames: usize,
        frame_idx: usize,
        chan_idx: u16,
    }

    impl SineSource {
        fn new(sample_rate: u32, channels: u16, freq: f32, secs: f32) -> Self {
            Self {
                sample_rate,
                channels,
                freq,
                total_frames: (sample_rate as f32 * secs) as usize,
                frame_idx: 0,
                chan_idx: 0,
            }
        }
    }

    impl Iterator for SineSource {
        type Item = i16;

        fn next(&mut self) -> Option<i16> {
            if self.frame_idx >= self.total_frames {
                return None;
            }
            let t = self.frame_idx as f32 / self.sample_rate as f32;
            let val = ((t * self.freq * TAU).sin() * 16000.0) as i16;
            self.chan_idx += 1;
            if self.chan_idx >= self.channels {
                self.chan_idx = 0;
                self.frame_idx += 1;
            }
            Some(val)
        }
    }

    impl Source for SineSource {
        fn current_frame_len(&self) -> Option<usize> {
            None
        }
        fn channels(&self) -> u16 {
            self.channels
        }
        fn sample_rate(&self) -> u32 {
            self.sample_rate
        }
        fn total_duration(&self) -> Option<Duration> {
            None
        }
    }

    /// 通过过零率估算单声道主频（Hz）
    fn estimate_freq_hz(samples: &[i16], channels: usize, sample_rate: u32) -> f32 {
        let mut crossings = 0usize;
        let total_frames = samples.len() / channels;
        let start = total_frames / 10;
        let end = total_frames * 9 / 10;
        for f in (start + 1)..end {
            let prev = samples[(f - 1) * channels];
            let curr = samples[f * channels];
            if (prev <= 0 && curr > 0) || (prev >= 0 && curr < 0) {
                crossings += 1;
            }
        }
        let duration_secs = (end - start) as f32 / sample_rate as f32;
        (crossings as f32 / 2.0) / duration_secs
    }

    #[test]
    fn unity_speed_is_bit_exact_bypass() {
        let sr = 44_100;
        let ch = 2;
        let raw: Vec<i16> = SineSource::new(sr, ch, 440.0, 0.5).collect();
        let speed = Arc::new(AtomicU32::new(1.0f32.to_bits()));
        let out: Vec<i16> =
            PitchPreservingSource::new(SineSource::new(sr, ch, 440.0, 0.5), speed).collect();
        assert_eq!(out, raw, "1.0x 原速应当零损耗直通");
    }

    #[test]
    fn speed_up_shortens_duration_and_preserves_pitch() {
        let sr = 44_100;
        let ch = 2;
        let secs = 2.0;
        let freq = 440.0;
        let speed = Arc::new(AtomicU32::new(1.5f32.to_bits()));
        let out: Vec<i16> =
            PitchPreservingSource::new(SineSource::new(sr, ch, freq, secs), speed).collect();

        let out_secs = (out.len() / ch as usize) as f32 / sr as f32;
        let expected_secs = secs / 1.5;
        assert!(
            (out_secs - expected_secs).abs() < 0.12,
            "1.5x 输出时长应接近 {expected_secs:.2}s，实际 {out_secs:.2}s"
        );

        let est_freq = estimate_freq_hz(&out, ch as usize, sr);
        assert!(
            (est_freq - freq).abs() < 15.0,
            "1.5x 音调应保持在 {freq}Hz 附近，实际 {est_freq:.1}Hz"
        );
    }

    #[test]
    fn slow_down_lengthens_duration_and_preserves_pitch() {
        let sr = 44_100;
        let ch = 2;
        let secs = 1.5;
        let freq = 440.0;
        let speed = Arc::new(AtomicU32::new(0.75f32.to_bits()));
        let out: Vec<i16> =
            PitchPreservingSource::new(SineSource::new(sr, ch, freq, secs), speed).collect();

        let out_secs = (out.len() / ch as usize) as f32 / sr as f32;
        let expected_secs = secs / 0.75;
        assert!(
            (out_secs - expected_secs).abs() < 0.15,
            "0.75x 输出时长应接近 {expected_secs:.2}s，实际 {out_secs:.2}s"
        );

        let est_freq = estimate_freq_hz(&out, ch as usize, sr);
        assert!(
            (est_freq - freq).abs() < 15.0,
            "0.75x 音调应保持在 {freq}Hz 附近，实际 {est_freq:.1}Hz"
        );
    }

    #[test]
    fn dynamic_speed_switching_is_smooth_and_preserves_pitch() {
        let sr = 44_100;
        let ch = 2;
        let freq = 440.0;
        let speed = Arc::new(AtomicU32::new(1.0f32.to_bits()));
        let mut src =
            PitchPreservingSource::new(SineSource::new(sr, ch, freq, 2.5), speed.clone());

        let mut all = Vec::new();
        // 第一段 0.5s：1.0x 原速
        for _ in 0..(sr as usize * ch as usize / 2) {
            all.push(src.next().unwrap());
        }
        // 切到 1.5x 播 0.5s
        speed.store(1.5f32.to_bits(), Ordering::Relaxed);
        for _ in 0..(sr as usize * ch as usize / 2) {
            all.push(src.next().unwrap());
        }
        // 切回 1.0x 播 0.5s
        speed.store(1.0f32.to_bits(), Ordering::Relaxed);
        for _ in 0..(sr as usize * ch as usize / 2) {
            all.push(src.next().unwrap());
        }
        // 切到 0.75x 播完剩余
        speed.store(0.75f32.to_bits(), Ordering::Relaxed);
        all.extend(src);

        let est_freq = estimate_freq_hz(&all, ch as usize, sr);
        assert!(
            (est_freq - freq).abs() < 20.0,
            "动态调速全过程主频应稳定在 {freq}Hz 附近，实际 {est_freq:.1}Hz"
        );
    }
}
