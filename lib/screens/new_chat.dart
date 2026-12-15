import 'package:flutter/material.dart';

import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import '../widgets/common.dart';
import 'chat.dart';

class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key, this.draft = ''});
  final String draft;

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _q = TextEditingController();
  List<Map<String, Object?>> _contacts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Engine.list('contacts')
        .then((c) {
          if (mounted) setState(() => _contacts = c);
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => _loading = false);
        });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(String number) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(address: number, draft: widget.draft),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final digits = q.replaceAll(RegExp(r'\D'), '');
    final list = q.isEmpty
        ? _contacts
        : _contacts.where((c) {
            final name = (c['name'] as String).toLowerCase();
            final num = (c['number'] as String).replaceAll(RegExp(r'\D'), '');
            return name.contains(q) || (digits.length >= 2 && num.contains(digits));
          }).toList();
    final looksLikeNumber = RegExp(r'^\+?[\d\s-]{3,}$').hasMatch(_q.text.trim());
    return Scaffold(
      backgroundColor: context.groupedPage,
      appBar: AppBar(
        backgroundColor: context.groupedPage,
        leading: IconButton(
          tooltip: 'Back',
          icon: HeroIcon(AppIcons.back),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('New message'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppDesign.screenH, 4, AppDesign.screenH, 8),
            child: TextField(
              controller: _q,
              autofocus: true,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                hintText: 'Type a name or number',
                prefixIcon: Padding(padding: const EdgeInsets.all(12), child: HeroIcon(AppIcons.search, size: 20)),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (v) {
                if (looksLikeNumber) _open(v.trim());
              },
            ),
          ),
          if (_loading) const DelayedProgress(),
          if (!_loading && list.isEmpty && !looksLikeNumber)
            Expanded(
              child: EmptyState(
                icon: AppIcons.user,
                title: _contacts.isEmpty ? 'No contacts' : 'No matching contacts',
                body: _contacts.isEmpty
                    ? 'Type a phone number above to start a chat. Allow Contacts in Android settings to see names here.'
                    : 'Check the spelling, or type a phone number.',
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 16),
                children: [
                  GroupedList(
                    children: [
                      if (looksLikeNumber)
                        ListTile(
                          leading: CircleAvatar(
                            radius: 24,
                            backgroundColor: context.colors.primaryContainer,
                            child: HeroIcon(AppIcons.send, size: 20, color: context.colors.onPrimaryContainer),
                          ),
                          title: Text('Send to ${_q.text.trim()}'),
                          onTap: () => _open(_q.text.trim()),
                        ),
                      for (final c in list.take(200))
                        ListTile(
                          leading: Avatar(name: c['name'] as String, address: c['number'] as String),
                          title: Text(c['name'] as String),
                          subtitle: Text(c['number'] as String),
                          onTap: () => _open(c['number'] as String),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
