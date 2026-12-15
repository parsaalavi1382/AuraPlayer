import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/storage/app_storage_guard.dart';
import '../../models/player_state_model.dart';
import '../theme/aura_theme.dart';

const String kAuraPlayerVersion = 'v2.0.0-beta.1';
const String kAuraPlayerLicense = 'GPL-3.0';
const String kAuraPlayerRepoUrl = 'https://github.com/parsaalavi1382/AuraPlayer';

/// Settings view: Music Folders, Theme Selector (4 palettes), and Artist Separators.
class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView>
    with WidgetsBindingObserver {
  late List<String> _draftSeparators;
  late List<String> _draftDisabled;
  bool _draftDirty = false;
  late List<String> _draftGenreSeparators;
  late List<String> _draftGenreDisabled;
  bool _draftGenreDirty = false;
  bool _hasAllFilesAccess = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final settings = ref.read(libraryProvider).settings;
    _draftSeparators = List<String>.of(settings.artistSeparators);
    _draftDisabled = List<String>.of(settings.disabledSeparators);
    _draftGenreSeparators = List<String>.of(settings.genreSeparators);
    _draftGenreDisabled = List<String>.of(settings.disabledGenreSeparators);
    _refreshAllFilesAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAllFilesAccess();
    }
  }

  Future<void> _refreshAllFilesAccess() async {
    if (!Platform.isAndroid && !AppStorageGuard.testForceAndroidMode) return;
    final granted = await AppStorageGuard.hasAllFilesAccess();
    if (mounted && granted != _hasAllFilesAccess) {
      setState(() => _hasAllFilesAccess = granted);
    }
  }

  void _syncDraftIfClean(AppSettings settings) {
    if (!_draftDirty) {
      _draftSeparators = List<String>.of(settings.artistSeparators);
      _draftDisabled = List<String>.of(settings.disabledSeparators);
    }
    if (!_draftGenreDirty) {
      _draftGenreSeparators = List<String>.of(settings.genreSeparators);
      _draftGenreDisabled = List<String>.of(settings.disabledGenreSeparators);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final (settings, isScanning, scanCurrent, scanTotal, scanCurrentFile) =
        ref.watch(
      libraryProvider.select(
        (s) => (
          s.settings,
          s.isScanning,
          s.scanCurrent,
          s.scanTotal,
          s.scanCurrentFile,
        ),
      ),
    );
    final notifier = ref.read(libraryProvider.notifier);
    _syncDraftIfClean(settings);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'MUSIC FOLDERS',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
              ),
              onPressed:
                  isScanning ? null : notifier.selectAndScanMusicFolder,
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('Select Music Folder'),
            ),
            if (settings.musicFolders.isNotEmpty) ...[
              OutlinedButton.icon(
                key: const Key('settings_sync_now_button'),
                onPressed: isScanning
                    ? null
                    : () async {
                        final summary = await notifier.rescanAllFolders();
                        if (!context.mounted || summary == null) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Sync complete: ${summary.totalFound} tracks checked (${summary.added} added, ${summary.updated} updated).',
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('Sync Now'),
              ),
              OutlinedButton.icon(
                key: const Key('settings_full_rescan_button'),
                onPressed: isScanning
                    ? null
                    : () async {
                        final summary = await notifier.fullRescanAllFolders();
                        if (!context.mounted || summary == null) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Full rescan complete: ${summary.totalFound} tracks scanned (${summary.updated} updated, ${summary.added} added).',
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.manage_search_rounded, size: 18),
                label: const Text('Full Rescan'),
              ),
            ],
          ],
        ),
        if (isScanning) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: scanTotal > 0 ? scanCurrent / scanTotal : null,
            minHeight: 3,
          ),
          const SizedBox(height: 6),
          Text(
            scanTotal > 0
                ? 'Scanning $scanCurrent/$scanTotal: $scanCurrentFile'
                : 'Scanning folders...',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        if (settings.musicFolders.isEmpty)
          Text(
            'No folders added yet.',
            style: TextStyle(color: palette.textSecondary, fontSize: 13),
          )
        else
          ...settings.musicFolders.map(
            (folder) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.folder_rounded, color: palette.accent),
                title: Text(
                  folder,
                  style: TextStyle(color: palette.textPrimary, fontSize: 13),
                ),
                trailing: IconButton(
                  icon: Icon(Icons.delete_outline, color: palette.danger),
                  tooltip: 'Remove folder from library',
                  onPressed: () => notifier.removeMusicFolder(folder),
                ),
              ),
            ),
          ),

        if (Platform.isAndroid || AppStorageGuard.testForceAndroidMode) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('settings_all_files_access_tile'),
            margin: EdgeInsets.zero,
            child: SwitchListTile(
              secondary: Icon(
                _hasAllFilesAccess
                    ? Icons.verified_user_outlined
                    : Icons.folder_off_outlined,
                color: _hasAllFilesAccess
                    ? palette.accent
                    : palette.textSecondary,
              ),
              title: Text(
                'All Files Access',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                _hasAllFilesAccess
                    ? 'Granted — AuraPlayer can edit tags, manage lyrics, and delete audio files without repeated prompts.'
                    : 'Not granted — tap to open Android Settings for one-time file write/delete access.',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                ),
              ),
              value: _hasAllFilesAccess,
              onChanged: (_) async {
                await AppStorageGuard.requestAllFilesAccess();
                await _refreshAllFilesAccess();
              },
            ),
          ),
        ],

        const SizedBox(height: 28),
        Text(
          'VISUAL THEME',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: AuraPalette.all.map((p) {
            final selected = settings.theme == p.key;
            return ChoiceChip(
              label: Text(p.label),
              selected: selected,
              onSelected: (_) => notifier.setTheme(p.key),
            );
          }).toList(),
        ),

        if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) ...[
          const SizedBox(height: 28),
          Text(
            'AUDIO OUTPUT',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: SwitchListTile(
              key: const Key('settings_exclusive_audio_switch'),
              title: Text(
                'Exclusive / Bit-Perfect Output',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Bypasses the OS audio mixer for direct DAC sample-rate matching.',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
              value: settings.exclusiveAudioMode,
              activeThumbColor: palette.accent,
              onChanged: (next) async {
                final ok = await ref
                    .read(playbackControllerProvider)
                    .setExclusiveAudioMode(next);
                if (ok) {
                  await notifier.setExclusiveAudioMode(next);
                } else {
                  await notifier.setExclusiveAudioMode(false);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Exclusive audio mode unavailable (device busy or unsupported). Reverted to Shared mode.',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              },
            ),
          ),
        ],

        const SizedBox(height: 28),
        Text(
          'MULTI-ARTIST SEPARATORS',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Active separators automatically split collaborating artists during folder scans.',
          style: TextStyle(color: palette.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ..._draftSeparators.map((sep) {
              final enabled = !_draftDisabled.contains(sep);
              final canDelete = _draftSeparators.length > 1;
              return InputChip(
                label: Text(sep),
                selected: enabled,
                onSelected: (_) {
                  setState(() {
                    _draftDirty = true;
                    if (_draftDisabled.contains(sep)) {
                      _draftDisabled.remove(sep);
                    } else {
                      _draftDisabled.add(sep);
                    }
                  });
                },
                deleteIcon: const Icon(Icons.close_rounded, size: 16),
                deleteButtonTooltipMessage: canDelete
                    ? 'Remove separator'
                    : 'At least one separator is required',
                onDeleted: canDelete
                    ? () {
                        setState(() {
                          _draftDirty = true;
                          _draftSeparators.remove(sep);
                          _draftDisabled.remove(sep);
                        });
                      }
                    : null,
              );
            }),
            ActionChip(
              key: const Key('settings_add_separator_button'),
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add'),
              tooltip: 'Add artist separator',
              onPressed: () => _showAddSeparatorDialog(context),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              key: const Key('settings_save_separators_button'),
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: (!_draftDirty || isScanning)
                  ? null
                  : () async {
                      final summary = await notifier.applyArtistSeparators(
                        separators: _draftSeparators,
                        disabled: _draftDisabled,
                      );
                      if (!context.mounted) return;
                      setState(() => _draftDirty = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            summary != null
                                ? 'Separators saved & ${summary.totalFound} tracks rescanned.'
                                : 'Artist separators saved.',
                          ),
                        ),
                      );
                    },
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Save'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const Key('settings_reset_separators_button'),
              onPressed: isScanning
                  ? null
                  : () {
                      setState(() {
                        _draftSeparators = List<String>.of(
                          kDefaultArtistSeparators,
                        );
                        _draftDisabled = <String>[];
                        _draftDirty = true;
                      });
                    },
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset'),
            ),
          ],
        ),

        const SizedBox(height: 28),
        Text(
          'MULTI-GENRE SEPARATORS',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Active separators automatically split multi-genre tags across the Genres tab and track chips (tracks edited via Edit Metadata always split only on ";").',
          style: TextStyle(color: palette.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ..._draftGenreSeparators.map((sep) {
              final enabled = !_draftGenreDisabled.contains(sep);
              final canDelete = _draftGenreSeparators.length > 1;
              return InputChip(
                key: Key('settings_genre_sep_chip_$sep'),
                label: Text(sep),
                selected: enabled,
                onSelected: settings.multiGenreEnabled
                    ? (_) {
                        setState(() {
                          _draftGenreDirty = true;
                          if (_draftGenreDisabled.contains(sep)) {
                            _draftGenreDisabled.remove(sep);
                          } else {
                            _draftGenreDisabled.add(sep);
                          }
                        });
                      }
                    : null,
                deleteIcon: const Icon(Icons.close_rounded, size: 16),
                deleteButtonTooltipMessage: canDelete
                    ? 'Remove separator'
                    : 'At least one separator is required',
                onDeleted: (canDelete && settings.multiGenreEnabled)
                    ? () {
                        setState(() {
                          _draftGenreDirty = true;
                          _draftGenreSeparators.remove(sep);
                          _draftGenreDisabled.remove(sep);
                        });
                      }
                    : null,
              );
            }),
            ActionChip(
              key: const Key('settings_add_genre_separator_button'),
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add'),
              tooltip: 'Add genre separator',
              onPressed: settings.multiGenreEnabled
                  ? () => _showAddGenreSeparatorDialog(context)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton.icon(
              key: const Key('settings_save_genre_separators_button'),
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: (!_draftGenreDirty || isScanning)
                  ? null
                  : () async {
                      await notifier.applyGenreSeparators(
                        separators: _draftGenreSeparators,
                        disabled: _draftGenreDisabled,
                      );
                      if (!context.mounted) return;
                      setState(() => _draftGenreDirty = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Genre separators saved & applied.'),
                        ),
                      );
                    },
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Save'),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const Key('settings_reset_genre_separators_button'),
              onPressed: isScanning
                  ? null
                  : () {
                      setState(() {
                        _draftGenreSeparators = List<String>.of(
                          kDefaultGenreSeparators,
                        );
                        _draftGenreDisabled = List<String>.of(
                          kDefaultDisabledGenreSeparators,
                        );
                        _draftGenreDirty = true;
                      });
                    },
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset'),
            ),
          ],
        ),

        const SizedBox(height: 32),
        Text(
          'ABOUT',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        Card(
          key: const Key('settings_about_card'),
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  Icons.music_note_rounded,
                  color: palette.accent,
                ),
                title: Text(
                  'AuraPlayer',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  'Version $kAuraPlayerVersion • License: $kAuraPlayerLicense',
                  style: TextStyle(color: palette.textSecondary, fontSize: 12.5),
                ),
              ),
              Divider(height: 1, color: palette.border),
              ListTile(
                key: const Key('settings_about_github_tile'),
                leading: Icon(
                  Icons.code_rounded,
                  color: palette.textSecondary,
                ),
                title: Text(
                  'GitHub Repository',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  kAuraPlayerRepoUrl,
                  style: TextStyle(color: palette.accent, fontSize: 12.5),
                ),
                trailing: Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
                onTap: () async {
                  await Clipboard.setData(
                    const ClipboardData(text: kAuraPlayerRepoUrl),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('GitHub repository URL copied to clipboard.'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showAddSeparatorDialog(BuildContext context) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _AddSeparatorDialog(
        title: 'Add Artist Separator',
        hintText: 'e.g. ft., feat., ;, &',
      ),
    );
    if (!mounted) return;
    if (value != null &&
        value.trim().isNotEmpty &&
        !_draftSeparators.contains(value)) {
      setState(() {
        _draftDirty = true;
        _draftSeparators.add(value);
      });
    }
  }

  Future<void> _showAddGenreSeparatorDialog(BuildContext context) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _AddSeparatorDialog(
        title: 'Add Genre Separator',
        hintText: 'e.g. ;, ,, /, &',
      ),
    );
    if (!mounted) return;
    if (value != null &&
        value.trim().isNotEmpty &&
        !_draftGenreSeparators.contains(value)) {
      setState(() {
        _draftGenreDirty = true;
        _draftGenreSeparators.add(value);
      });
    }
  }
}

class _AddSeparatorDialog extends StatefulWidget {
  final String title;
  final String hintText;

  const _AddSeparatorDialog({
    required this.title,
    required this.hintText,
  });

  @override
  State<_AddSeparatorDialog> createState() => _AddSeparatorDialogState();
}

class _AddSeparatorDialogState extends State<_AddSeparatorDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          hintText: widget.hintText,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
