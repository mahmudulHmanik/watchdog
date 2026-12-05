import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../layout/adaptive.dart';

/// A pushed page: an [AppBar] on compact windows; on wider ones the shell's
/// top bar stays (it owns "back"), so only a heading row with [actions].
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.actions = const [],
    this.maxWidth = double.infinity,
    required this.body,
  });
  final String title;
  final List<Widget> actions;
  final Widget body;

  /// The widest the body gets: past it the heading is centred along with it.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (chromeOf(context) == Chrome.compact) {
      return Scaffold(
        appBar: AppBar(title: Text(title), actions: actions),
        body: body,
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, c) {
                // Lines up with a poster grid of the same width.
                final edge =
                    PosterGridSpec.of(
                      c.maxWidth,
                      TextScaler.noScaling,
                    ).padding +
                    math.max(0.0, (c.maxWidth - maxWidth) / 2);
                return Padding(
                  padding: EdgeInsets.fromLTRB(edge, 12, edge, 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        ...actions,
                      ],
                    ),
                  ),
                );
              },
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
