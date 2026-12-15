import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_model.dart';
import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../widgets/common.dart';
import '../widgets/expressive.dart';

/// What the engine found on GitHub: {current, latest, newer, notes, pageUrl, hasApk, size, ...}.
typedef UpdateInfo = Map<String, Object?>;

/// Once a day after launch: if a newer version is out (and not skipped), offer it in a sheet.
Future<void> autoCheckForUpdate(BuildContext context) async {
  UpdateInfo? info;
  try {
    info = await Engine.map('updateCheck', {'auto': true});
  } catch (_) {
    return; // Offline or GitHub unreachable: try again another day, quietly.
  }
  if (info == null || info['newer'] != true || !context.mounted) return;
  await showModalBottomSheet<void>(
    sheetAnimationStyle: sheetMotion(context),
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Update available', style: ctx.text.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Messages ${info!['latest']} is out. You have ${info['current']}.',
              style: ctx.text.bodyMedium?.copyWith(color: ctx.textSecondary),
            ),
            if ((info['notes'] as String? ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(info['notes'] as String, maxLines: 6, overflow: TextOverflow.ellipsis, style: ctx.text.bodyMedium),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                TextButton(
                  onPressed: () {
                    Engine.call('updateSkip', {'version': info!['latest']});
                    Navigator.pop(ctx);
                  },
                  child: const Text('Skip this version'),
                ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => UpdateScreen(initial: info, startDownload: true)),
                    );
                  },
                  child: const Text('Update'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Settings → Updates: this version, a check for a newer one, and download and install.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key, this.initial, this.startDownload = false});
  final UpdateInfo? initial;
  final bool startDownload;

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

enum _Phase { checking, ready, downloading, downloaded, error }

class _UpdateScreenState extends State<UpdateScreen> {
  UpdateInfo? _info;
  _Phase _phase = _Phase.checking;
  String? _error;
  double _progress = 0;
  StreamSubscription<EngineEvent>? _sub;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _sub = Engine.events.listen((e) {
      if (e.type == 'updateProgress' && mounted && _phase == _Phase.downloading) {
        setState(() => _progress = (e.data as num).toDouble());
      }
    });
    if (widget.initial != null) {
      _info = widget.initial;
      _phase = widget.initial!['downloaded'] == true ? _Phase.downloaded : _Phase.ready;
      if (widget.startDownload && _phase == _Phase.ready) _download();
    } else {
      _check();
    }
  }

  Future<void> _check() async {
    setState(() {
      _phase = _Phase.checking;
      _error = null;
    });
    try {
      final info = await Engine.map('updateCheck', {'auto': false});
      if (!mounted) return;
      setState(() {
        _info = info;
        _phase = info?['downloaded'] == true && info?['newer'] == true ? _Phase.downloaded : _Phase.ready;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = _Phase.error;
          _error = "Couldn't reach GitHub. Check your internet connection and try again.";
        });
      }
    }
  }

  Future<void> _download() async {
    HapticFeedback.selectionClick();
    setState(() {
      _phase = _Phase.downloading;
      _progress = 0;
    });
    try {
      await Engine.call('updateDownload');
      if (!mounted) return;
      setState(() => _phase = _Phase.downloaded);
      _install();
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.error;
          _error = e.message ?? 'The download failed.';
        });
      }
    }
  }

  Future<void> _install() async {
    final r = await Engine.call<String>('updateInstall');
    if (!mounted) return;
    if (r == 'permission') {
      showToast(context, 'Allow "Install unknown apps" for Messages, then come back and tap Install');
    } else if (r == 'missing') {
      setState(() => _phase = _Phase.ready);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context);
    final info = _info;
    final newer = info?['newer'] == true;
    final secondary = context.text.bodyMedium?.copyWith(color: context.textSecondary);
    final current = info?['current'] as String? ?? m.appVersion;

    Widget status;
    switch (_phase) {
      case _Phase.checking:
        status = const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: LoadingIndicator()),
        );
      case _Phase.error:
        status = Text(_error ?? 'Something went wrong.', style: secondary);
      case _Phase.ready || _Phase.downloading || _Phase.downloaded:
        if (info?['latest'] == null) {
          status = Text('No releases have been published yet.', style: secondary);
        } else if (!newer) {
          status = Row(
            children: [
              HeroIcon(AppIcons.check, color: context.success),
              const SizedBox(width: 10),
              Expanded(child: Text("You're on the latest version.", style: context.text.titleSmall)),
            ],
          );
        } else {
          status = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Messages ${info!['latest']} is available', style: context.text.titleMedium),
              if ((info['notes'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(info['notes'] as String, style: context.text.bodyMedium),
              ],
              const SizedBox(height: 16),
              if (_phase == _Phase.downloading) ...[
                WavyProgress(value: _progress > 0 ? _progress : null),
                const SizedBox(height: 6),
                Text('Downloading… ${(_progress * 100).round()}%', style: secondary),
              ] else if (info['hasApk'] != true)
                Text('This release has no app file attached yet.', style: secondary)
              else if (_phase == _Phase.downloaded)
                FilledButton(onPressed: _install, child: const Text('Install'))
              else
                FilledButton(
                  onPressed: _download,
                  child: Text(
                    (info['size'] as num? ?? 0) > 0
                        ? 'Download and install (${((info['size'] as num) / 1048576).toStringAsFixed(1)} MB)'
                        : 'Download and install',
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Android asks you to confirm the install. Your messages and settings stay.',
                style: context.text.bodySmall?.copyWith(color: context.textSecondary),
              ),
            ],
          );
        }
    }

    return Scaffold(
      backgroundColor: context.groupedPage,

      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          CollapsingTitleBar(
            leading: IconButton(
              tooltip: 'Back',
              icon: HeroIcon(AppIcons.back),
              onPressed: () => Navigator.maybePop(context),
            ),
            title: 'Updates',
          ),
        ],
        body: ListView(
          padding: const EdgeInsets.all(AppDesign.screenH),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('This version', style: context.text.labelLarge?.copyWith(color: context.textSecondary)),
                  const SizedBox(height: 2),
                  Text('Messages $current', style: context.text.titleLarge),
                  const SizedBox(height: 16),
                  status,
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_phase != _Phase.checking && _phase != _Phase.downloading)
              OutlinedButton(onPressed: _check, child: const Text('Check again')),
            const SizedBox(height: 12),
            AppCard(
              padding: EdgeInsets.zero,
              child: AppSwitchTile(
                title: const Text('Check automatically'),
                subtitle: Text('Once a day. Only reads the version number from GitHub.', style: context.text.bodySmall),
                value: m.settings['updateAutoCheck'] != false,
                onChanged: (v) => m.set('updateAutoCheck', v),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
