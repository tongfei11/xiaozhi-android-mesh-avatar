import 'package:material_ui/material_ui.dart';
import '../services/app_store.dart';
import 'avatar_library.dart';
import 'config_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store});
  final AppStore store;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('我的小智')),
    body: AnimatedBuilder(
      animation: store,
      builder:
          (context, _) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '智能体',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed:
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ConfigScreen(store: store),
                              ),
                            ),
                        icon: const Icon(Icons.add),
                        label: const Text('添加'),
                      ),
                    ],
                  ),
                  for (final p in store.profiles)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          p.id == store.activeId
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                        ),
                        title: Text(p.name),
                        subtitle: Text(
                          '${p.kind.name == 'official' ? '官方服务' : '自定义服务'} · ${store.avatar(p.avatarId)?.name ?? '缺少形象'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () async {
                          await store.select(p.id);
                          if (context.mounted) Navigator.pop(context);
                        },
                        trailing: PopupMenuButton<String>(
                          tooltip: '管理智能体',
                          itemBuilder:
                              (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('编辑配置'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除智能体'),
                                ),
                              ],
                          onSelected: (action) async {
                            if (action == 'edit') {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder:
                                      (_) => ConfigScreen(
                                        store: store,
                                        profile: p,
                                      ),
                                ),
                              );
                            } else {
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder:
                                    (c) => AlertDialog(
                                      title: const Text('删除这个智能体？'),
                                      content: Text(
                                        '将移除“${p.name}”的本地连接配置，形象保留在形象库。',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed:
                                              () => Navigator.pop(c, false),
                                          child: const Text('取消'),
                                        ),
                                        FilledButton(
                                          onPressed:
                                              () => Navigator.pop(c, true),
                                          child: const Text('删除'),
                                        ),
                                      ],
                                    ),
                              );
                              if (confirm == true) {
                                await store.deleteProfile(p.id);
                              }
                            }
                          },
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.face_retouching_natural),
                      title: const Text('形象库'),
                      subtitle: Text('${store.avatars.length} 个形象'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap:
                          () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AvatarLibrary(store: store),
                            ),
                          ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'VAD 自动判断语音起止；播放期间需要设备回声消除支持，才启用语音打断。环境噪声和扬声器摆放仍会影响识别。',
                    style: TextStyle(fontSize: 12, color: Color(0xff666b69)),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('开源许可'),
                    subtitle: const Text('小智伴侣 · 0.1.0 (0005)'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap:
                        () => showLicensePage(
                          context: context,
                          applicationName: '小智伴侣',
                          applicationVersion: '0.1.0 (0005)',
                        ),
                  ),
                ],
              ),
            ),
          ),
    ),
  );
}
