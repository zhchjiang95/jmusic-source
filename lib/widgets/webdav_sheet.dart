import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:jmusic/core/responsive.dart';
import 'package:jmusic/providers/webdav_provider.dart';
import 'package:jmusic/services/webdav_service.dart';

/// WebDAV 音乐源管理底部弹窗（支持浏览并手动选择远程文件夹）
class WebDavSheet extends ConsumerStatefulWidget {
  const WebDavSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const SafeArea(
        top: false,
        child: SingleChildScrollView(child: WebDavSheet()),
      ),
    );
  }

  @override
  ConsumerState<WebDavSheet> createState() => _WebDavSheetState();
}

class _WebDavSheetState extends ConsumerState<WebDavSheet> {
  bool _showAddForm = false;
  final _nameController = TextEditingController(text: 'WebDAV');
  final _urlController = TextEditingController();
  final _userController = TextEditingController();
  final _passController = TextEditingController();
  bool _isAdding = false;

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  /// 格式化已选目录摘要文本
  String _formatSelectedDirs(List<String> dirs) {
    if (dirs.isEmpty) return '扫描范围: 全部目录';
    final names = dirs.map((d) {
      final parts = d.split('/').where((s) => s.isNotEmpty).toList();
      return parts.isEmpty ? '/' : parts.join('/');
    }).toList();
    return '已选目录 (${dirs.length}): ${names.join('、')}';
  }

  @override
  Widget build(BuildContext context) {
    final webDav = ref.watch(webDavProvider);
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        16,
        24,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 拖拽指示条
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // 标题
          Row(
            children: [
              const Icon(Icons.cloud_outlined, color: Colors.white70),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'WebDAV 音乐源',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!_showAddForm)
                IconButton(
                  onPressed: () => setState(() => _showAddForm = true),
                  icon: const Icon(Icons.add, color: Colors.white70),
                  tooltip: '添加',
                ),
            ],
          ),
          const SizedBox(height: 8),

          Text(
            '连接 WebDAV 后可手动勾选要扫描的文件夹，避免混入电影等其他目录',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),

          // 错误提示
          if (webDav.error != null)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: Colors.redAccent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      webDav.error!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // 已有配置列表
          if (webDav.configs.isNotEmpty) ...[
            ...webDav.configs.asMap().entries.map((entry) {
              final idx = entry.key;
              final config = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_shared_rounded,
                      color: theme.colorScheme.primary.withValues(alpha: 0.85),
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            config.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            config.url,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.4),
                              fontSize: 11.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _formatSelectedDirs(config.selectedDirs),
                            style: TextStyle(
                              color: config.selectedDirs.isEmpty
                                  ? Colors.white.withValues(alpha: 0.5)
                                  : theme.colorScheme.primary
                                      .withValues(alpha: 0.9),
                              fontSize: 11.5,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    // 修改选中目录按钮
                    IconButton(
                      tooltip: '选择文件夹',
                      onPressed: () => _pickDirsForExisting(idx, config),
                      icon: const Icon(
                        Icons.folder_open_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ),
                    // 删除配置按钮
                    IconButton(
                      tooltip: '删除',
                      onPressed: () =>
                          ref.read(webDavProvider.notifier).removeConfig(idx),
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.white38,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              );
            }),
            // 歌曲数量 + 扫描状态
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Text(
                    '${webDav.songs.length} 首云端歌曲',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 12,
                    ),
                  ),
                  const Spacer(),
                  if (webDav.isScanning)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    TextButton(
                      onPressed: () =>
                          ref.read(webDavProvider.notifier).scanAll(),
                      child: const Text('刷新', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
          ],

          // 添加表单
          if (_showAddForm) ...[
            const Divider(color: Colors.white12),
            const SizedBox(height: 12),
            _buildTextField(_nameController, '名称', '如: 我的音乐库'),
            const SizedBox(height: 10),
            _buildTextField(
              _urlController,
              'WebDAV 地址',
              'http://192.168.1.10:8080',
            ),
            const SizedBox(height: 10),
            _buildTextField(_userController, '用户名（无密码可留空）', ''),
            const SizedBox(height: 10),
            _buildTextField(_passController, '密码（无密码可留空）', '', obscure: true),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _showAddForm = false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white54,
                      side: const BorderSide(color: Colors.white24),
                    ),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _isAdding ? null : _connectAndAddConfig,
                    child: _isAdding
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('连接并选择目录'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label,
    String hint, {
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: const TextStyle(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
        hintText: hint,
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.2)),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  /// 连接新 WebDAV 源，拉取远程目录列表并弹出目录选择器
  Future<void> _connectAndAddConfig() async {
    final url = _urlController.text.trim();
    final user = _userController.text.trim();
    final pass = _passController.text.trim();
    final name = _nameController.text.trim();

    if (url.isEmpty) return;

    setState(() => _isAdding = true);

    final draftConfig = WebDavConfig(
      url: url,
      username: user,
      password: pass,
      name: name.isEmpty ? 'WebDAV' : name,
    );

    // 先拉取根目录子文件夹（同时完成连接验证）
    final rootDirs = await ref
        .read(webDavProvider.notifier)
        .listSubdirectories(draftConfig, '/');

    if (!mounted) return;
    setState(() => _isAdding = false);

    if (rootDirs == null) {
      // 连接失败，错误信息已写入 webDav.error
      return;
    }

    List<String> selectedDirs = const [];
    if (rootDirs.isNotEmpty) {
      final picked = await _WebDavDirPickerDialog.show(
        context: context,
        config: draftConfig,
        initialDirs: rootDirs,
        initialSelected: const [],
      );
      if (picked == null || !mounted) return; // 用户取消
      selectedDirs = picked;
    }

    setState(() => _isAdding = true);
    final finalConfig = draftConfig.copyWith(selectedDirs: selectedDirs);
    final ok = await ref
        .read(webDavProvider.notifier)
        .addConfig(finalConfig, skipTest: true);

    if (mounted) {
      setState(() => _isAdding = false);
      if (ok) {
        setState(() => _showAddForm = false);
        _urlController.clear();
        _userController.clear();
        _passController.clear();
        _nameController.text = 'WebDAV';
      }
    }
  }

  /// 为已有 WebDAV 配置重新选择要扫描的文件夹
  Future<void> _pickDirsForExisting(int index, WebDavConfig config) async {
    final rootDirs = await ref
        .read(webDavProvider.notifier)
        .listSubdirectories(config, '/');

    if (!mounted || rootDirs == null) return;

    final picked = await _WebDavDirPickerDialog.show(
      context: context,
      config: config,
      initialDirs: rootDirs,
      initialSelected: config.selectedDirs,
    );

    if (picked == null || !mounted) return;
    await ref.read(webDavProvider.notifier).updateConfigDirs(index, picked);
  }
}

/// WebDAV 远程文件夹浏览与多选对话框（支持逐级进入子目录与面包屑导航）
class _WebDavDirPickerDialog extends ConsumerStatefulWidget {
  final WebDavConfig config;
  final List<WebDavFile> initialDirs;
  final List<String> initialSelected;

  const _WebDavDirPickerDialog({
    required this.config,
    required this.initialDirs,
    required this.initialSelected,
  });

  /// 返回选中目录路径列表；返回 `null` 表示取消操作；返回空列表表示扫描全部根目录
  static Future<List<String>?> show({
    required BuildContext context,
    required WebDavConfig config,
    required List<WebDavFile> initialDirs,
    required List<String> initialSelected,
  }) {
    return showDialog<List<String>>(
      context: context,
      builder: (_) => _WebDavDirPickerDialog(
        config: config,
        initialDirs: initialDirs,
        initialSelected: initialSelected,
      ),
    );
  }

  @override
  ConsumerState<_WebDavDirPickerDialog> createState() =>
      _WebDavDirPickerDialogState();
}

class _WebDavDirPickerDialogState
    extends ConsumerState<_WebDavDirPickerDialog> {
  /// 目录浏览栈（栈顶为当前展示的目录；每一项保存 (显示名, 请求路径, 是否来自 href)）
  final List<({String label, String path, bool isFromHref})> _pathStack = [
    (label: '根目录', path: '/', isFromHref: false),
  ];

  late List<WebDavFile> _currentDirs;
  late Set<String> _selectedDirs;
  bool _loading = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _currentDirs = widget.initialDirs;
    _selectedDirs = Set<String>.from(widget.initialSelected);
  }

  /// 进入下一级目录或跳转到面包屑某层级
  Future<void> _navigateTo(int stackIndex) async {
    if (stackIndex < 0 || stackIndex >= _pathStack.length) return;
    final target = _pathStack[stackIndex];
    setState(() {
      _pathStack.removeRange(stackIndex + 1, _pathStack.length);
      _loading = true;
      _loadError = null;
    });

    final dirs = await ref.read(webDavProvider.notifier).listSubdirectories(
          widget.config,
          target.path,
          isFromHref: target.isFromHref,
        );

    if (!mounted) return;
    setState(() {
      _loading = false;
      if (dirs == null) {
        _loadError = '无法读取该目录内容';
      } else {
        _currentDirs = dirs;
      }
    });
  }

  /// 点击文件夹进入其子目录
  Future<void> _enterDirectory(WebDavFile dir) async {
    setState(() {
      _pathStack.add((label: dir.name, path: dir.href, isFromHref: true));
      _loading = true;
      _loadError = null;
    });

    final dirs = await ref.read(webDavProvider.notifier).listSubdirectories(
          widget.config,
          dir.href,
          isFromHref: true,
        );

    if (!mounted) return;
    setState(() {
      _loading = false;
      if (dirs == null) {
        _loadError = '无法读取子目录';
        _currentDirs = [];
      } else {
        _currentDirs = dirs;
      }
    });
  }

  void _toggleSelect(String href) {
    setState(() {
      if (_selectedDirs.contains(href)) {
        _selectedDirs.remove(href);
      } else {
        _selectedDirs.add(href);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Dialog(
      backgroundColor: const Color(0xFF1E1E2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: EdgeInsets.symmetric(
        horizontal: context.isCompact ? 14 : 24,
        vertical: 20,
      ),
      child: Container(
        width: context.adaptiveDialogWidth(480),
        constraints: BoxConstraints(
          maxHeight: context.adaptiveDialogMaxHeight(0.78),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 标题栏
            Row(
              children: [
                Icon(Icons.folder_copy_rounded, color: primary, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '选择要扫描的 WebDAV 文件夹',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
            Text(
              '勾选需要导入音乐的文件夹（可点击文件夹进入子目录；不勾选则默认扫描整个根目录）',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.48),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),

            // 面包屑导航条
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < _pathStack.length; i++) ...[
                      if (i > 0)
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      InkWell(
                        onTap: i == _pathStack.length - 1
                            ? null
                            : () => _navigateTo(i),
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            _pathStack[i].label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: i == _pathStack.length - 1
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: i == _pathStack.length - 1
                                  ? primary
                                  : Colors.white70,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // 目录列表
            Flexible(
              child: Container(
                constraints: const BoxConstraints(minHeight: 160),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: _loading
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : _loadError != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                _loadError!,
                                style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          )
                        : _currentDirs.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    '该目录下没有更多子文件夹',
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.4),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                itemCount: _currentDirs.length,
                                separatorBuilder: (_, _) => Divider(
                                  height: 1,
                                  color: Colors.white.withValues(alpha: 0.05),
                                ),
                                itemBuilder: (context, index) {
                                  final dir = _currentDirs[index];
                                  final checked =
                                      _selectedDirs.contains(dir.href);
                                  return ListTile(
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    leading: Checkbox(
                                      value: checked,
                                      activeColor: primary,
                                      onChanged: (_) => _toggleSelect(dir.href),
                                    ),
                                    title: Row(
                                      children: [
                                        Icon(
                                          Icons.folder_rounded,
                                          size: 18,
                                          color: checked
                                              ? primary
                                              : Colors.amberAccent
                                                  .withValues(alpha: 0.8),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            dir.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: checked
                                                  ? Colors.white
                                                  : Colors.white
                                                      .withValues(alpha: 0.85),
                                              fontSize: 13.5,
                                              fontWeight: checked
                                                  ? FontWeight.w600
                                                  : FontWeight.normal,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    trailing: IconButton(
                                      tooltip: '进入子目录',
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                        color: Colors.white54,
                                        size: 20,
                                      ),
                                      onPressed: () => _enterDirectory(dir),
                                    ),
                                    onTap: () => _enterDirectory(dir),
                                  );
                                },
                              ),
              ),
            ),
            const SizedBox(height: 12),

            // 已选状态 + 底部确认栏
            Row(
              children: [
                Expanded(
                  child: Text(
                    _selectedDirs.isEmpty
                        ? '未勾选（将扫描全部根目录）'
                        : '已选择 ${_selectedDirs.length} 个文件夹',
                    style: TextStyle(
                      color: _selectedDirs.isEmpty
                          ? Colors.white54
                          : primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_selectedDirs.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _selectedDirs.clear()),
                    child: const Text('清空', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.of(context)
                      .pop(_selectedDirs.toList()..sort()),
                  child: Text(
                    _selectedDirs.isEmpty ? '扫描全部' : '确认 (${_selectedDirs.length})',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
