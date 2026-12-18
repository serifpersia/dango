import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../core/ui_mode.dart';

class WebUiScreen extends StatefulWidget {
  final VoidCallback onExit;

  const WebUiScreen({super.key, required this.onExit});

  @override
  State<WebUiScreen> createState() => _WebUiScreenState();
}

class _WebUiScreenState extends State<WebUiScreen> {
  static const _edgeWidth = 20.0;
  static const _swipeDistance = 48.0;

  late final AndroidWebViewController _controller =
      AndroidWebViewController(AndroidWebViewControllerCreationParams())
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..loadRequest(LoadRequestParams(uri: Uri.parse(webUiUrl)));
  late final AndroidWebViewWidget _webView = AndroidWebViewWidget(
    AndroidWebViewWidgetCreationParams(
      controller: _controller,
      displayWithHybridComposition: true,
    ),
  );
  ScaffoldMessengerState? _messenger;
  double _drag = 0;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _messenger = ScaffoldMessenger.of(context);
      _messenger!.showSnackBar(
        const SnackBar(
          content: Text('Swipe in from either edge to return to native UI'),
          duration: Duration(seconds: 4),
        ),
      );
    });
  }

  @override
  void dispose() {
    _messenger?.removeCurrentSnackBar();
    super.dispose();
  }

  void _exit() {
    if (_exiting) return;
    _exiting = true;
    widget.onExit();
  }

  Widget _swipeZone({required bool fromLeft}) => Positioned(
    top: 0,
    bottom: 0,
    left: fromLeft ? 0 : null,
    right: fromLeft ? null : 0,
    width: _edgeWidth,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _drag = 0,
      onHorizontalDragUpdate: (details) {
        final delta = details.primaryDelta ?? 0;
        _drag += fromLeft ? delta : -delta;
        if (_drag >= _swipeDistance) _exit();
      },
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _exit();
    },
    child: Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(child: _webView.build(context)),
          _swipeZone(fromLeft: true),
          _swipeZone(fromLeft: false),
        ],
      ),
    ),
  );
}
