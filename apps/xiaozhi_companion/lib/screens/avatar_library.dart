import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../services/app_store.dart';

class AvatarLibrary extends StatefulWidget {
  const AvatarLibrary({
    super.key,
    required this.store,
    this.select = false,
    this.selected,
  });
  final AppStore store;
  final bool select;
  final String? selected;
  @override
  State<AvatarLibrary> createState() => _AvatarLibraryState();
}

class _AvatarLibraryState extends State<AvatarLibrary> {
  bool _busy = false;
  String? _error;
  Future<void> _import() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
      );
      if (files != null) {
        for (final file in files.files) {
          if (!file.name.toLowerCase().endsWith('.mavatar')) {
            throw const FormatException('请选择 .mavatar 形象包');
          }
          if (file.size > 64 * 1024 * 1024) {
            throw const FormatException('单个形象包不能超过 64MB');
          }
          final bytes = file.bytes ?? await File(file.path!).readAsBytes();
          await widget.store.importAvatar(bytes);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is FormatException ? e.message : '导入失败，请检查形象包后重试';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.select ? '选择形象' : '形象库'),
      actions: [
        IconButton(
          tooltip: '导入形象',
          onPressed: _busy ? null : _import,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
    body: AnimatedBuilder(
      animation: widget.store,
      builder:
          (context, _) => Column(
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Expanded(
                child:
                    widget.store.avatars.isEmpty
                        ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.face_retouching_natural,
                                size: 48,
                              ),
                              const SizedBox(height: 16),
                              const Text('把喜欢的角色带进来'),
                              const SizedBox(height: 8),
                              const Text('支持 Mesh Avatar Studio 导出的 .mavatar'),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: _busy ? null : _import,
                                icon: const Icon(Icons.add),
                                label: const Text('导入形象'),
                              ),
                            ],
                          ),
                        )
                        : GridView.builder(
                          padding: const EdgeInsets.all(16),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 230,
                                mainAxisExtent: 230,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: widget.store.avatars.length,
                          itemBuilder: (context, i) {
                            final a = widget.store.avatars[i];
                            final selected = a.id == widget.selected;
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap:
                                    widget.select
                                        ? () => Navigator.pop(context, a.id)
                                        : null,
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          CustomPaint(painter: _Checkerboard()),
                                          Image.file(
                                            File(a.previewPath),
                                            fit: BoxFit.contain,
                                            cacheWidth: 400,
                                            errorBuilder:
                                                (_, e, st) => const Icon(
                                                  Icons.broken_image_outlined,
                                                ),
                                          ),
                                          if (selected)
                                            const Positioned(
                                              top: 8,
                                              right: 8,
                                              child: Icon(
                                                Icons.check_circle,
                                                color: Color(0xff337d76),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    ListTile(
                                      dense: true,
                                      title: Text(
                                        a.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing:
                                          widget.select
                                              ? null
                                              : IconButton(
                                                tooltip: '删除形象',
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 20,
                                                ),
                                                onPressed: () async {
                                                  try {
                                                    await widget.store
                                                        .deleteAvatar(a);
                                                  } catch (_) {
                                                    if (mounted) {
                                                      setState(() {
                                                        _error =
                                                            '此形象正在使用，请先为智能体更换形象';
                                                      });
                                                    }
                                                  }
                                                },
                                              ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
              ),
            ],
          ),
    ),
  );
}

class _Checkerboard extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    for (var x = 0; x < size.width; x += 14) {
      for (var y = 0; y < size.height; y += 14) {
        p.color =
            ((x ~/ 14 + y ~/ 14) % 2 == 0)
                ? const Color(0xfff8f7f3)
                : const Color(0xffedede7);
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 14, 14), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Checkerboard oldDelegate) => false;
}
