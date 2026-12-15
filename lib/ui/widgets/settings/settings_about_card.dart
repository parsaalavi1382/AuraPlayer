import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/aura_theme.dart';

/// About / Version / License / GitHub Repository card shown at the bottom of
/// `SettingsView`.
class SettingsAboutCard extends StatelessWidget {
  final String version;
  final String license;
  final String repoUrl;

  const SettingsAboutCard({
    super.key,
    required this.version,
    required this.license,
    required this.repoUrl,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                  'Version $version • License: $license',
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
                  repoUrl,
                  style: TextStyle(color: palette.accent, fontSize: 12.5),
                ),
                trailing: Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: repoUrl));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content:
                          Text('GitHub repository URL copied to clipboard.'),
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
}
