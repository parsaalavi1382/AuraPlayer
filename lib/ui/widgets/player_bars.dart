import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../models/player_state_model.dart';
import '../../models/track.dart';
import '../theme/aura_theme.dart';
import 'artist/choose_artist_sheet.dart';
import 'artwork_widget.dart';
import 'common/artist_links_text.dart';
import 'common/hoverable_link_text.dart';
import 'lottie_icon_button.dart';
import 'lyrics/lyrics_editor_modal.dart';
import 'side_panel.dart';
import 'tracks/desktop_track_context_menu.dart';
import 'tracks/mobile_track_action_sheet.dart';



part 'player/mini_player_bar.dart';
part 'player/desktop_mini_player.dart';
part 'player/mobile_mini_player.dart';
part 'player/player_controls.dart';
part 'player/blurred_cover_backdrop.dart';
part 'player/cover_art_carousel.dart';
part 'player/full_player_overlay.dart';
part 'player/desktop_full_player.dart';
part 'player/mobile_full_player.dart';
