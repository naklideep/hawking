import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/register_screen.dart';
import '../screens/auth/forgot_password_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/home/search_screen.dart';
import '../screens/channels/create_channel_screen.dart';
import '../screens/channels/channel_detail_screen.dart';
import '../screens/groups/channel_groups_screen.dart';
import '../screens/groups/create_group_screen.dart';
import '../screens/groups/group_chat_screen.dart';
import '../screens/chat/private_chat_screen.dart';

class AppRouter {
  static GoRouter createRouter(AuthProvider authProvider) {
    return GoRouter(
      initialLocation: '/',
      refreshListenable: authProvider,
      redirect: (context, state) {
        final loggingIn = state.matchedLocation == '/login' ||
            state.matchedLocation == '/register' ||
            state.matchedLocation == '/forgot-password';

        if (authProvider.isLoading) return null;

        if (!authProvider.isAuthenticated) {
          return loggingIn ? null : '/login';
        }

        if (loggingIn) {
          return '/';
        }

        return null;
      },
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const HomeScreen(),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: '/register',
          builder: (context, state) => const RegisterScreen(),
        ),
        GoRoute(
          path: '/forgot-password',
          builder: (context, state) => const ForgotPasswordScreen(),
        ),
        GoRoute(
          path: '/search',
          builder: (context, state) => const SearchScreen(),
        ),
        GoRoute(
          path: '/create-channel',
          builder: (context, state) => const CreateChannelScreen(),
        ),
        GoRoute(
          path: '/channel/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return ChannelDetailScreen(channelId: id);
          },
        ),
        GoRoute(
          path: '/channel/:id/groups',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return ChannelGroupsScreen(channelId: id);
          },
        ),
        GoRoute(
          path: '/channel/:id/create-group',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return CreateGroupScreen(channelId: id);
          },
        ),
        GoRoute(
          path: '/group/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return GroupChatScreen(groupId: id);
          },
        ),
        GoRoute(
          path: '/chat/user/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return PrivateChatScreen(otherUserId: id);
          },
        ),
      ],
    );
  }
}
