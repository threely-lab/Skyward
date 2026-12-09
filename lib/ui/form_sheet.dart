import 'dart:async';

import 'package:skyward/ui/dialog.dart';
import 'package:skyward/ui/inherited.dart';
import 'package:skyward/ui/sheet.dart';
import 'package:skyward/ui/sheet_navigator.dart';
import 'package:skyward/ui/shape.dart';
import 'package:skyward/ui/surface.dart';
import 'package:material_ui/material_ui.dart';

const double _width = 440;
const double _maxHeight = 720;
const double _margin = 40;
const double _compactMargin = 24;

/// A form in a card centered over the navigator, moving as a dialog does.
class FormSheetRoute<T> extends PopupRoute<T>
    with SheetCoverRouteMixin<T>, AlertMotionRouteMixin<T>, AlertHostRoute<T> {
  FormSheetRoute({
    required this.builder,
    required this.barrierColor,
    required this.barrierLabel,
    this.backgroundColor,
    this.maxHeight = _maxHeight,
    this.preferredAspectRatio,
  }) : assert(
         preferredAspectRatio == null ||
             (preferredAspectRatio.isFinite && preferredAspectRatio > 0),
       );

  final WidgetBuilder builder;
  final Color? backgroundColor;
  final double maxHeight;
  final double? preferredAspectRatio;

  @override
  final Color barrierColor;

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  final _dismissHandler = ValueNotifier<SheetDismissHandler?>(null);

  @override
  VoidCallback get onBarrierDismiss =>
      () => unawaited(_dismiss());

  Future<void> _dismiss() async {
    final handler = _dismissHandler.value;
    if (handler != null) {
      await handler();
    } else {
      await navigator?.maybePop();
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return ElevatedSurfaceTheme(
      child: _FormSheet(
        backgroundColor: backgroundColor,
        dismissHandler: _dismissHandler,
        maxHeight: maxHeight,
        preferredAspectRatio: preferredAspectRatio,
        builder: builder,
      ),
    );
  }

  @override
  void dispose() {
    _dismissHandler.dispose();
    super.dispose();
  }
}

class _FormSheet extends StatelessWidget {
  const _FormSheet({
    required this.backgroundColor,
    required this.dismissHandler,
    required this.maxHeight,
    required this.preferredAspectRatio,
    required this.builder,
  });

  final Color? backgroundColor;
  final ValueNotifier<SheetDismissHandler?> dismissHandler;
  final double maxHeight;
  final double? preferredAspectRatio;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final margin = MediaQuery.sizeOf(context).width < _width
        ? _compactMargin
        : _margin;
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(margin).copyWith(bottom: margin + keyboard),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.clamp(0.0, _width);
              final availableHeight = constraints.maxHeight < maxHeight
                  ? constraints.maxHeight
                  : maxHeight;
              final height = preferredAspectRatio == null
                  ? maxHeight
                  : (width / preferredAspectRatio!).clamp(0.0, availableHeight);
              return Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _width,
                    maxHeight: height,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    height: preferredAspectRatio == null ? null : height,
                    child: Material(
                      color:
                          backgroundColor ??
                          SurfaceLevel.page.colorOf(theme.colorScheme),
                      shape: theme.dialogTheme.shape ?? AppShape.xxl,
                      clipBehavior: Clip.antiAlias,
                      child: MediaQuery.removeViewInsets(
                        context: context,
                        removeBottom: true,
                        child: SheetProvider(
                          type: SheetType.formSheet,
                          child: SheetDismissScope(
                            handler: dismissHandler,
                            child: Builder(builder: builder),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
