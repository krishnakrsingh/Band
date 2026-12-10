import 'package:flutter/cupertino.dart';

import 'features.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.store});
  final AppStore store;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static const List<_Step> _steps = <_Step>[
    _Step(
      icon: CupertinoIcons.gauge,
      color: CupertinoColors.black,
      title: 'Meet your H59',
      body: 'A screenless band that tracks your heart, steps and sleep — '
          'and buzzes silently so you never miss a moment.',
    ),
    _Step(
      icon: CupertinoIcons.bell,
      color: CupertinoColors.black,
      title: 'A few permissions',
      body: 'Bluetooth lets the app talk to your band. Notification access is '
          'optional — it only decides when the band should buzz. '
          'Notification text never leaves this phone.',
    ),
    _Step(
      icon: CupertinoIcons.bluetooth,
      color: CupertinoColors.black,
      title: 'Find your band',
      body: 'Keep your band nearby and charged. After setup, tap Connect on '
          'the Today screen — it scans and picks your H59 automatically.',
    ),
    _Step(
      icon: CupertinoIcons.check_mark_circled_solid,
      color: CupertinoColors.black,
      title: 'You’re ready',
      body: 'Connect once, and every sync afterwards is a single tap away.',
    ),
  ];

  void _next() {
    widget.store.tap();
    if (_page < _steps.length - 1) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOut,
      );
    } else {
      widget.store.finishOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: IosColor.background(context),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Align(
              alignment: Alignment.topRight,
              child: CupertinoButton(
                onPressed: widget.store.finishOnboarding,
                child: Text('Skip',
                    style: IosType.body
                        .copyWith(color: IosColor.secondary(context))),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                itemCount: _steps.length,
                itemBuilder: (context, i) =>
                    _OnboardingPage(step: _steps[i], store: widget.store),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List<Widget>.generate(
                _steps.length,
                (i) => AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _page
                        ? IosColor.label(context)
                        : IosColor.tertiary(context),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
            const SizedBox(height: IosSpace.lg),
            Padding(
              padding: EdgeInsets.fromLTRB(
                  IosSpace.md, 0, IosSpace.md, bottom + IosSpace.lg),
              child: IosButton(
                expanded: true,
                label: _page == _steps.length - 1 ? 'Get started' : 'Continue',
                onPressed: _next,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String body;
}

class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({required this.step, required this.store});
  final _Step step;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: IosSpace.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(step.icon, size: 56, color: step.color),
          const SizedBox(height: IosSpace.xl),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: IosType.title1.copyWith(color: IosColor.label(context)),
          ),
          const SizedBox(height: IosSpace.md),
          Text(
            step.body,
            textAlign: TextAlign.center,
            style: IosType.subhead
                .copyWith(color: IosColor.secondary(context), height: 1.45),
          ),
          if (step.title == 'A few permissions') ...<Widget>[
            const SizedBox(height: IosSpace.lg),
            IosButton(
              expanded: true,
              label: 'Review permissions',
              onPressed: () {
                Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (ctx) => OnboardingPermissionsScreen(
                      store: store,
                      onContinue: () => Navigator.pop(ctx),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
