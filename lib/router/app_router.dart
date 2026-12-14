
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

// Ride screens
import '../screens/rides/rides_screen.dart';
import '../screens/rides/create_ride_screen.dart';
import '../screens/rides/ride_screen.dart';

class AppRouter {
  // Stores ride invitation when user needs to log in first.
  static String? _pendingInvite;

  static GoRouter createRouter(AuthProvider authProvider) {
    return GoRouter(
      initialLocation: '/',
      refreshListenable: authProvider,

      redirect: (context, state) {
        final path = state.matchedLocation;

        final loggingIn = path == '/login' ||
            path == '/register' ||
            path == '/forgot-password';

        if (authProvider.isLoading) return null;

        // User is not authenticated.
        if (!authProvider.isAuthenticated) {
          // Preserve ride invitation before redirecting to login.
          if (path.startsWith('/join/')) {
            _pendingInvite = path;
          }

          return loggingIn ? null : '/login';
        }

        // User has logged in. Restore pending ride invitation.
        if (_pendingInvite != null) {
          final target = _pendingInvite;
          _pendingInvite = null;
          return target;
        }

        // Authenticated user should not remain on auth screens.
        return loggingIn ? '/' : null;
      },

      routes: [
        // Home
        GoRoute(
          path: '/',
          builder: (context, state) => const HomeScreen(),
        ),

        // Authentication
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

        // Search
        GoRoute(
          path: '/search',
          builder: (context, state) => const SearchScreen(),
        ),

        // Channels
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

        // Groups
        GoRoute(
          path: '/group/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return GroupChatScreen(groupId: id);
          },
        ),

        // Private Chat
        GoRoute(
          path: '/chat/user/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return PrivateChatScreen(otherUserId: id);
          },
        ),

        // Rides
        GoRoute(
          path: '/rides',
          builder: (context, state) => const RidesScreen(),
        ),
        GoRoute(
          path: '/join/:id',
          builder: (context, state) {
            return RidesScreen(
              inviteId: state.pathParameters['id'],
            );
          },
        ),
        GoRoute(
          path: '/create-ride',
          builder: (context, state) => const CreateRideScreen(),
        ),
        GoRoute(
          path: '/ride/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return RideScreen(rideId: id);
          },
        ),
      ],
    );
  }
}
