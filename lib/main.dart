
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

// Firebase configuration
import 'firebase_options.dart';

// App configuration
import 'config/theme.dart';

// Providers
import 'providers/auth_provider.dart';
import 'providers/channel_provider.dart';

// Router
import 'router/app_router.dart';

// Firebase Cloud Messaging
import 'services/fcm_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Initialize Firebase Cloud Messaging
  await FcmService.initialize();

  runApp(const PubSubApp());
}

class PubSubApp extends StatelessWidget {
  const PubSubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => ChannelProvider(),
        ),
      ],
      child: const _AppRouterHost(),
    );
  }
}

class _AppRouterHost extends StatefulWidget {
  const _AppRouterHost({super.key});

  @override
  State<_AppRouterHost> createState() => _AppRouterHostState();
}

class _AppRouterHostState extends State<_AppRouterHost> {
  GoRouter? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Create the router only once.
    _router ??= AppRouter.createRouter(
      context.read<AuthProvider>(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'PubSub Chat',
      debugShowCheckedModeBanner: false,
      theme: ThemeConfig.lightTheme,
      darkTheme: ThemeConfig.darkTheme,
      themeMode: ThemeMode.light,
      routerConfig: _router!,
    );
  }

  @override
  void dispose() {
    _router?.dispose();
    super.dispose();
  }
}
