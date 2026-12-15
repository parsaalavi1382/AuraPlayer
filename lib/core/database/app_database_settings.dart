part of 'app_database.dart';

/// AppSettings, SavedPlayerState, and per-track lyrics source preference
/// serialization for [AppDatabase].
mixin _AppDatabaseSettingsDao on _AppDatabaseBase {
  Future<AppSettings> loadSettings() async {
    final raw = await _getKv(AppDatabase._settingsKey);
    if (raw == null) return const AppSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AppSettings(
        musicFolders: (map['music_folders'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        artistSeparators: (map['artist_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            kDefaultArtistSeparators,
        disabledSeparators: (map['disabled_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        multiGenreEnabled: (map['multi_genre_enabled'] as bool?) ?? true,
        genreSeparators: (map['genre_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            kDefaultGenreSeparators,
        disabledGenreSeparators: (map['disabled_genre_separators'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            kDefaultDisabledGenreSeparators,
        theme: (map['theme'] as String?) ?? 'dark',
        albumViewMode: AlbumViewMode.fromName(map['album_view_mode'] as String?),
        albumSortField:
            AlbumSortField.fromName(map['album_sort_field'] as String?),
        albumSortAscending: (map['album_sort_ascending'] as bool?) ?? true,
        albumReleaseDateColWidth:
            ((map['album_release_date_col_width'] as num?)?.toDouble() ?? 130.0)
                .clamp(88.0, 240.0),
        albumDurationColWidth:
            ((map['album_duration_col_width'] as num?)?.toDouble() ?? 96.0)
                .clamp(64.0, 180.0),
        artistViewMode:
            ArtistViewMode.fromName(map['artist_view_mode'] as String?),
        artistSortField:
            ArtistSortField.fromName(map['artist_sort_field'] as String?),
        artistSortAscending: (map['artist_sort_ascending'] as bool?) ?? true,
        artistTrackCountColWidth:
            ((map['artist_track_count_col_width'] as num?)?.toDouble() ?? 120.0)
                .clamp(88.0, 240.0),
        artistDurationColWidth:
            ((map['artist_duration_col_width'] as num?)?.toDouble() ?? 96.0)
                .clamp(64.0, 180.0),
        genreViewMode:
            GenreViewMode.fromName(map['genre_view_mode'] as String?),
        genreSortField:
            GenreSortField.fromName(map['genre_sort_field'] as String?),
        genreSortAscending: (map['genre_sort_ascending'] as bool?) ?? true,
        genreTrackCountColWidth:
            ((map['genre_track_count_col_width'] as num?)?.toDouble() ?? 120.0)
                .clamp(88.0, 240.0),
        genreDurationColWidth:
            ((map['genre_duration_col_width'] as num?)?.toDouble() ?? 96.0)
                .clamp(64.0, 180.0),
        playlistSortField: PlaylistSortField.fromName(
          map['playlist_sort_field'] as String?,
        ),
        playlistSortAscending:
            (map['playlist_sort_ascending'] as bool?) ?? true,
        playlistDetailSorts: _parsePlaylistDetailSorts(
          map['playlist_detail_sorts'],
        ),
        sidePanelWidth: ((map['side_panel_width'] as num?)?.toDouble() ??
                kDefaultSidePanelWidth)
            .clamp(kMinSidePanelWidth, kMaxSidePanelWidth),
        exclusiveAudioMode: (map['exclusive_audio_mode'] as bool?) ?? false,
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _setKv(
      AppDatabase._settingsKey,
      jsonEncode({
        'music_folders': settings.musicFolders,
        'artist_separators': settings.artistSeparators,
        'disabled_separators': settings.disabledSeparators,
        'multi_genre_enabled': settings.multiGenreEnabled,
        'genre_separators': settings.genreSeparators,
        'disabled_genre_separators': settings.disabledGenreSeparators,
        'theme': settings.theme,
        'album_view_mode': settings.albumViewMode.name,
        'album_sort_field': settings.albumSortField.name,
        'album_sort_ascending': settings.albumSortAscending,
        'album_release_date_col_width': settings.albumReleaseDateColWidth,
        'album_duration_col_width': settings.albumDurationColWidth,
        'artist_view_mode': settings.artistViewMode.name,
        'artist_sort_field': settings.artistSortField.name,
        'artist_sort_ascending': settings.artistSortAscending,
        'artist_track_count_col_width': settings.artistTrackCountColWidth,
        'artist_duration_col_width': settings.artistDurationColWidth,
        'genre_view_mode': settings.genreViewMode.name,
        'genre_sort_field': settings.genreSortField.name,
        'genre_sort_ascending': settings.genreSortAscending,
        'genre_track_count_col_width': settings.genreTrackCountColWidth,
        'genre_duration_col_width': settings.genreDurationColWidth,
        'playlist_sort_field': settings.playlistSortField.name,
        'playlist_sort_ascending': settings.playlistSortAscending,
        'playlist_detail_sorts': {
          for (final entry in settings.playlistDetailSorts.entries)
            entry.key: {
              'field': entry.value.field.name,
              'ascending': entry.value.ascending,
            },
        },
        'side_panel_width': settings.sidePanelWidth,
        'exclusive_audio_mode': settings.exclusiveAudioMode,
      }),
    );
  }

  Map<String, PlaylistDetailSortConfig> _parsePlaylistDetailSorts(Object? raw) {
    if (raw is! Map) return const {};
    final parsed = <String, PlaylistDetailSortConfig>{};
    for (final entry in raw.entries) {
      final key = entry.key?.toString();
      final val = entry.value;
      if (key == null || key.isEmpty || val is! Map) continue;
      parsed[key] = PlaylistDetailSortConfig(
        field: PlaylistDetailSortField.fromName(val['field'] as String?),
        ascending: (val['ascending'] as bool?) ?? true,
      );
    }
    return Map<String, PlaylistDetailSortConfig>.unmodifiable(parsed);
  }

  Future<SavedPlayerState> loadPlayerState() async {
    final raw = await _getKv(AppDatabase._playerStateKey);
    if (raw == null) return const SavedPlayerState();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final queue =
          (map['queue'] as List?)?.map((e) => e.toString()).toList() ??
              const [];
      final originalQueue = (map['original_queue'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          queue;
      return SavedPlayerState(
        currentTrackPath: map['current_track_path'] as String?,
        positionSeconds: (map['position_seconds'] as num?)?.toDouble() ?? 0.0,
        queue: queue,
        originalQueue: originalQueue,
        queueIndex: (map['queue_index'] as num?)?.toInt() ?? -1,
        repeatMode: AuraRepeatMode.fromStorage(map['repeat_mode'] as String?),
        shuffle: (map['shuffle'] as bool?) ?? false,
        volume: (map['volume'] as num?)?.toDouble() ?? 0.7,
        audioOutputDevice:
            (map['audio_output_device'] as String?) ?? 'auto',
      );
    } catch (_) {
      return const SavedPlayerState();
    }
  }

  Future<void> savePlayerState(SavedPlayerState state) async {
    await _setKv(
      AppDatabase._playerStateKey,
      jsonEncode({
        'current_track_path': state.currentTrackPath,
        'position_seconds': state.positionSeconds,
        'queue': state.queue,
        'original_queue': state.originalQueue,
        'queue_index': state.queueIndex,
        'repeat_mode': state.repeatMode.storageKey,
        'shuffle': state.shuffle,
        'volume': state.volume,
        'audio_output_device': state.audioOutputDevice,
      }),
    );
  }

  /// Returns `'auto'` or an explicit preferred lyrics source (`'ttml'`,
  /// `'json'`, `'lrc'`, `'txt'`, `'embedded'`) for [trackPath].
  Future<String> getTrackLyricsSourcePreference(String trackPath) async {
    if (trackPath.isEmpty) return 'auto';
    final raw = await _getKv(AppDatabase._lyricsSourcePrefsKey);
    if (raw == null || raw.isEmpty) return 'auto';
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final val = map[normalizePathKey(trackPath)] as String?;
      if (val != null && AppDatabase._validLyricsSources.contains(val)) {
        return val;
      }
    } catch (_) {}
    return 'auto';
  }

  /// Persists the preferred lyrics display source for [trackPath]. Passing
  /// `'auto'` clears any per-track override so default priority order applies.
  Future<void> setTrackLyricsSourcePreference(
    String trackPath,
    String source,
  ) async {
    if (trackPath.isEmpty) return;
    final key = normalizePathKey(trackPath);
    Map<String, dynamic> map = <String, dynamic>{};
    final raw = await _getKv(AppDatabase._lyricsSourcePrefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    if (source == 'auto' || !AppDatabase._validLyricsSources.contains(source)) {
      map.remove(key);
    } else {
      map[key] = source;
    }
    await _setKv(AppDatabase._lyricsSourcePrefsKey, jsonEncode(map));
  }
}
