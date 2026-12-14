import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/platform_bridge.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'entry_detail.dart';
import 'entry_edit_screen.dart';
import 'generator_sheet.dart';
import 'recovery_setup_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _search = TextEditingController();
  EntryCategory? _filter;
  String? _selectedId; // used in two-pane layout

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<VaultEntry> _visible(List<VaultEntry> all) {
    final q = _search.text.trim().toLowerCase();
    final list = all.where((e) {
      if (_filter != null && e.category != _filter) return false;
      if (q.isEmpty) return true;
      return e.title.toLowerCase().contains(q) ||
          e.username.toLowerCase().contains(q) ||
          e.url.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return list;
  }

  Future<void> _add() async {
    final saved = await Navigator.of(context).push<VaultEntry>(
      MaterialPageRoute(builder: (_) => const EntryEditScreen(), fullscreenDialog: true),
    );
    if (saved != null && mounted && context.isExpanded) setState(() => _selectedId = saved.id);
  }

  void _open(VaultEntry e) {
    if (context.isExpanded) {
      setState(() => _selectedId = e.id);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => EntryDetailScreen(entryId: e.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = VaultScope.of(context);
    final expanded = context.isExpanded;
    final list = _visible(c.entries);
    final selected = c.byId(_selectedId);

    final actions = [
      IconButton(
        tooltip: 'Password generator',
        icon: const Icon(Icons.password_rounded),
        onPressed: () => showGeneratorSheet(context),
      ),
      IconButton(
        tooltip: 'Settings',
        icon: const Icon(Icons.settings_outlined),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
      IconButton(
        tooltip: 'Lock now',
        icon: const Icon(Icons.lock_outline_rounded),
        onPressed: c.lock,
      ),
      const SizedBox(width: 4),
    ];

    final listPane = _ListPane(
      entries: list,
      total: c.entries.length,
      search: _search,
      filter: _filter,
      selectedId: expanded ? _selectedId : null,
      onSearch: () => setState(() {}),
      onFilter: (f) => setState(() => _filter = f),
      onOpen: _open,
      onAdd: _add,
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Text('Passwords'),
        actions: actions,
      ),
      // The empty state has its own add button.
      floatingActionButton: c.entries.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add'),
            ),
      body: SafeArea(
        top: false,
        child: expanded
            ? Row(
                children: [
                  SizedBox(width: context.width >= 1200 ? 440 : 380, child: listPane),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: selected == null
                        ? const EmptyState(
                            icon: Icons.touch_app_outlined,
                            title: 'Select an item',
                            message: 'Choose a password from the list to see its details.',
                          )
                        : EntryDetailView(
                            key: ValueKey(selected.id),
                            entry: selected,
                            onDeleted: () => setState(() => _selectedId = null),
                          ),
                  ),
                ],
              )
            : listPane,
      ),
    );
  }
}

class _ListPane extends StatelessWidget {
  const _ListPane({
    required this.entries,
    required this.total,
    required this.search,
    required this.filter,
    required this.selectedId,
    required this.onSearch,
    required this.onFilter,
    required this.onOpen,
    required this.onAdd,
  });

  final List<VaultEntry> entries;
  final int total;
  final TextEditingController search;
  final EntryCategory? filter;
  final String? selectedId;
  final VoidCallback onSearch;
  final ValueChanged<EntryCategory?> onFilter;
  final ValueChanged<VaultEntry> onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final favorites = entries.where((e) => e.favorite).toList();
    final showGroups = favorites.isNotEmpty && search.text.isEmpty && filter == null;
    final rest = showGroups ? entries.where((e) => !e.favorite).toList() : entries;

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        const SliverToBoxAdapter(child: _RecoveryTip()),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SearchBar(
              controller: search,
              hintText: 'Search',
              elevation: const WidgetStatePropertyAll(0),
              leading: const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.search_rounded),
              ),
              trailing: [
                if (search.text.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      search.clear();
                      onSearch();
                    },
                  ),
              ],
              onChanged: (_) => onSearch(),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _chip(context, 'All', null, Icons.apps_rounded),
                for (final c in EntryCategory.values) _chip(context, c.label, c, c.icon),
              ],
            ),
          ),
        ),
        if (total == 0)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.lock_person_outlined,
              title: 'Your vault is empty',
              message: 'Add your first password to get started.',
              action: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size(180, 48)),
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add password'),
              ),
            ),
          )
        else if (entries.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(icon: Icons.search_off_rounded, title: 'No matches'),
          )
        else ...[
          if (showGroups) ...[
            const SliverToBoxAdapter(child: SectionLabel('Favorites')),
            _tiles(favorites),
            const SliverToBoxAdapter(child: SectionLabel('All items')),
          ],
          _tiles(rest),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ],
    );
  }

  Widget _chip(BuildContext context, String label, EntryCategory? value, IconData icon) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          label: Text(label),
          avatar: filter == value ? null : Icon(icon, size: 18),
          selected: filter == value,
          onSelected: (_) => onFilter(value),
        ),
      );

  Widget _tiles(List<VaultEntry> list) => SliverList.builder(
        itemCount: list.length,
        itemBuilder: (context, i) => _EntryTile(
          entry: list[i],
          selected: list[i].id == selectedId,
          onTap: () => onOpen(list[i]),
        ),
      );
}

/// One-time nudge to set up recovery, shown until done or dismissed.
class _RecoveryTip extends StatelessWidget {
  const _RecoveryTip();

  @override
  Widget build(BuildContext context) {
    final c = VaultScope.of(context);
    if (c.recoveryEnabled || !c.deviceAvailable || c.settings.recoveryTipHidden) {
      return const SizedBox.shrink();
    }
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Set up account recovery', style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('So you can get back in if you forget your master password.',
                style:
                    t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(children: [
                TextButton(
                  onPressed: () =>
                      c.updateSettings(c.settings.copyWith(recoveryTipHidden: true)),
                  child: const Text('Not now'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const RecoverySetupScreen())),
                  child: const Text('Set up'),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.selected, required this.onTap});
  final VaultEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = VaultScope.read(context);
    final subtitle = entry.username.isNotEmpty
        ? entry.username
        : (entry.url.isNotEmpty ? entry.url : entry.category.label);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: ListTile(
        selected: selected,
        selectedTileColor: t.colorScheme.secondaryContainer.withValues(alpha: 0.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: EntryAvatar(entry: entry),
        title: Row(children: [
          Flexible(
            child: Text(entry.title.isEmpty ? 'Untitled' : entry.title,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (entry.favorite) ...[
            const SizedBox(width: 6),
            Icon(Icons.star_rounded, size: 16, color: Colors.amber.shade600),
          ],
        ]),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: entry.password.isEmpty
            ? null
            : IconButton(
                tooltip: 'Copy password',
                icon: const Icon(Icons.copy_rounded, size: 20),
                onPressed: () {
                  PlatformBridge.copySecret(
                      entry.password, Duration(seconds: c.settings.clipboardClearSeconds));
                  showToast(context,
                      'Password copied. Clears in ${c.settings.clipboardClearSeconds}s');
                },
              ),
        onTap: onTap,
      ),
    );
  }
}
