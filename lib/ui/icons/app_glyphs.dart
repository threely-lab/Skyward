import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:skyward/ui/icons/glyph.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

part 'keyline_glyphs.dart';

abstract final class AppGlyphs {
  static const dashboard = _KeylineGlyphs.layoutDashboard;
  static const proxies = _KeylineGlyphs.globe;
  static const profiles = _KeylineGlyphs.fileText;
  static const requests = _KeylineGlyphs.clock;
  static const clock = requests;
  static const connections = _KeylineGlyphs.connections;
  static const dns = _KeylineGlyphs.server;
  static const resources = _KeylineGlyphs.archive;
  static const logs = _KeylineGlyphs.terminal;
  static const target = _KeylineGlyphs.focus;
  static const arrowBack = _KeylineGlyphs.arrowLeft;
  static const chevronBack = _KeylineGlyphs.chevronLeft;
  static const chevronForward = _KeylineGlyphs.chevronRight;
  static const chevronDown = _KeylineGlyphs.chevronDown;
  static const unfold = _KeylineGlyphs.chevronsUpDown;
  static const chevronUp = _KeylineGlyphs.chevronUp;
  static const picker = _KeylineGlyphs.chevronsDownUp;
  static const caretDown = _KeylineGlyphs.caretDown;
  static const arrowUp = _KeylineGlyphs.arrowUp;
  static const arrowDown = _KeylineGlyphs.arrowDown;
  static const openExternal = _KeylineGlyphs.squareArrowOutUpRight;
  static const undo = _KeylineGlyphs.undo;
  static const redo = _KeylineGlyphs.redo;
  static const sync = _KeylineGlyphs.refreshCw;
  static const refresh = _KeylineGlyphs.rotateCw;
  static const reset = _KeylineGlyphs.rotateCcw;
  static const export = _KeylineGlyphs.share;
  static const upload = _KeylineGlyphs.upload;
  static const add = _KeylineGlyphs.plus;
  static const remove = _KeylineGlyphs.minus;
  static const addCircle = _KeylineGlyphs.circlePlus;
  static const removeCircle = _KeylineGlyphs.circleMinus;
  static const close = _KeylineGlyphs.x;
  static const clearField = _KeylineGlyphs.circleX;
  static const check = _KeylineGlyphs.check;
  static const checkDouble = _KeylineGlyphs.doubleCheck;
  static const checkCircle = _KeylineGlyphs.circleCheck;
  static const block = _KeylineGlyphs.ban;
  static const info = _KeylineGlyphs.info;
  static const warning = _KeylineGlyphs.triangleAlert;
  static const error = _KeylineGlyphs.circleAlert;
  static const more = _KeylineGlyphs.moreVertical;
  static const moreLarge = more;
  static const moreHorizontal = _KeylineGlyphs.moreHorizontal;
  static const moreCircle = _KeylineGlyphs.circleMoreHorizontal;
  static const dragHandle = _KeylineGlyphs.gripHorizontal;
  static const sort = _KeylineGlyphs.listSort;
  static const filter = _KeylineGlyphs.filter;
  static const textShort = _KeylineGlyphs.textAlignStart;
  static const wrap = _KeylineGlyphs.textWrap;
  static const listAdd = _KeylineGlyphs.listPlus;
  static const edit = _KeylineGlyphs.pen;
  static const compose = _KeylineGlyphs.squarePen;
  static const delete = _KeylineGlyphs.bin;
  static const clearAll = _KeylineGlyphs.listX;
  static const copy = _KeylineGlyphs.copy;
  static const cut = _KeylineGlyphs.scissors;
  static const paste = _KeylineGlyphs.clipboardPaste;
  static const selectAll = _KeylineGlyphs.textSelect;
  static const deselect = _KeylineGlyphs.squareDashed;
  static const search = _KeylineGlyphs.search;
  static const matchCase = _KeylineGlyphs.caseSensitive;
  static const regex = _KeylineGlyphs.regex;
  static const importFile = _KeylineGlyphs.fileArrowDown;
  static const cloudDownload = _KeylineGlyphs.cloudDownload;
  static const cloudSync = _KeylineGlyphs.cloudSync;
  static const link = _KeylineGlyphs.link;
  static const send = _KeylineGlyphs.send;
  static const rules = _KeylineGlyphs.listChecks;
  static const rulePresets = _KeylineGlyphs.listFilter;
  static const code = _KeylineGlyphs.code;
  static const settings = _KeylineGlyphs.settings;
  static const sliders = _KeylineGlyphs.slidersHorizontal;
  static const wrench = _KeylineGlyphs.wrench;
  static const toggle = _KeylineGlyphs.toggleOff;
  static const toggleOn = _KeylineGlyphs.toggleOn;
  static const pin = _KeylineGlyphs.pin;
  static const eye = _KeylineGlyphs.eye;
  static const eyeOff = _KeylineGlyphs.eyeOff;
  static const lock = _KeylineGlyphs.lock;
  static const lockOpen = _KeylineGlyphs.unlock;
  static const key = _KeylineGlyphs.key;
  static const password = _KeylineGlyphs.keyRound;
  static const account = _KeylineGlyphs.user;
  static const sparkle = _KeylineGlyphs.sparkle;
  static const bolt = _KeylineGlyphs.zap;
  static const locate = _KeylineGlyphs.locateFixed;
  static const star = _KeylineGlyphs.star;
  static const puzzle = _KeylineGlyphs.puzzle;
  static const customize = _KeylineGlyphs.shapes;
  static const layers = _KeylineGlyphs.layers;
  static const sun = _KeylineGlyphs.sun;
  static const pureBlack = _KeylineGlyphs.moon;
  static const palette = _KeylineGlyphs.palette;
  static const paintbrush = _KeylineGlyphs.brush;
  static const eyedropper = _KeylineGlyphs.pipette;
  static const motion = _KeylineGlyphs.activity;
  static const blur = _KeylineGlyphs.blur;
  static const liquidGlass = _KeylineGlyphs.droplet;
  static const font = _KeylineGlyphs.type;
  static const textSize = _KeylineGlyphs.typeSize;
  static const language = _KeylineGlyphs.language;
  static const keyboard = _KeylineGlyphs.keyboard;
  static const photos = _KeylineGlyphs.images;
  static const camera = _KeylineGlyphs.camera;
  static const qrCode = _KeylineGlyphs.qrCode;
  static const torch = _KeylineGlyphs.flashlight;
  static const torchOff = _KeylineGlyphs.flashlightOff;
  static const torchAuto = _KeylineGlyphs.zap;
  static const vpn = _KeylineGlyphs.shieldCheck;
  static const status = _KeylineGlyphs.activity;
  static const verified = _KeylineGlyphs.badgeCheck;
  static const swap = _KeylineGlyphs.arrowRightLeft;
  static const shuffle = _KeylineGlyphs.shuffle;
  static const split = _KeylineGlyphs.split;
  static const speed = _KeylineGlyphs.gauge;
  static const dataUsage = _KeylineGlyphs.chartPie;
  static const memory = _KeylineGlyphs.circuitBoard;
  static const cpu = _KeylineGlyphs.cpu;
  static const devices = _KeylineGlyphs.monitorSmartphone;
  static const broom = _KeylineGlyphs.broom;
  static const wifi = _KeylineGlyphs.wifi;
  static const wifiOff = _KeylineGlyphs.wifiX;
  static const gavel = _KeylineGlyphs.gavel;
  static const appsList = _KeylineGlyphs.list;
  static const iconTile = _KeylineGlyphs.image;
  static const mapSheet = _KeylineGlyphs.map;
  static const globe = _KeylineGlyphs.globeNetwork;
  static const skip = _KeylineGlyphs.skipForward;
  static const power = _KeylineGlyphs.power;

  static Glyph sidebar(double progress) {
    final divider = lerpDouble(8.5, 11.5, progress)!;
    return Glyph([
      const GlyphBox(3, 4.5, 21, 19.5, 3.5),
      GlyphPolyline([
        GlyphVertex(divider, 4.5),
        GlyphVertex(divider, 19.5),
      ], role: GlyphRole.detail),
      for (final y in const [8.5, 11.0, 13.5])
        GlyphPolyline([
          GlyphVertex(5.5, y),
          GlyphVertex(divider - 2.5, y),
        ], role: GlyphRole.detail),
    ], matchTextDirection: true);
  }

  static Glyph playPause(double progress) {
    final fold = progress.clamp(0.0, 1.0);
    final turn = math.pi / 2 * progress;
    if (fold == 0) {
      return Glyph([
        GlyphPolyline([
          for (final corner in _playCorners) _turnedVertex(corner, turn),
        ], closed: true),
      ]);
    }
    return Glyph([
      for (final (half, bar) in _playHalves)
        GlyphPolyline([
          for (var i = 0; i < bar.length; i++)
            _turnedVertex(Offset.lerp(half[i], bar[i], fold)!, turn),
        ], closed: true),
    ]);
  }

  static const _playCorners = [
    Offset(8.3, 5.6),
    Offset(18.8, 12),
    Offset(8.3, 18.4),
  ];
  static const _playHalves = [
    (
      [Offset(8.3, 5.6), Offset(18.8, 12), Offset(18.8, 12), Offset(8.3, 12)],
      [
        Offset(5.9, 6.9),
        Offset(18.1, 6.9),
        Offset(18.1, 9.1),
        Offset(5.9, 9.1),
      ],
    ),
    (
      [Offset(8.3, 12), Offset(18.8, 12), Offset(18.8, 12), Offset(8.3, 18.4)],
      [
        Offset(5.9, 14.9),
        Offset(18.1, 14.9),
        Offset(18.1, 17.1),
        Offset(5.9, 17.1),
      ],
    ),
  ];

  static Glyph backFor(TargetPlatform platform) {
    if (kIsWeb) {
      return arrowBack;
    }
    return switch (platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => chevronBack,
      _ => arrowBack,
    };
  }

  static GlyphVertex _turnedVertex(Offset corner, double angle) {
    final offset = corner - const Offset(12, 12);
    return GlyphVertex(
      12 + offset.dx * math.cos(angle) - offset.dy * math.sin(angle),
      12 + offset.dx * math.sin(angle) + offset.dy * math.cos(angle),
      1.2,
    );
  }
}
