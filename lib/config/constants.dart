/// Application-wide constants for the PubSub Chat application.
library;

/// Central repository for all application constants.
class AppConstants {
  AppConstants._();

  // ─── App Info ──────────────────────────────────────────────────────
  static const String appName = 'PubSub Chat';
  static const String appVersion = '1.0.0';

  // ─── Firestore Collections ─────────────────────────────────────────
  static const String usersCollection = 'users';
  static const String channelsCollection = 'channels';
  static const String groupsCollection = 'groups';
  static const String conversationsCollection = 'conversations';
  static const String messagesSubcollection = 'messages';
  static const String membersSubcollection = 'members';
  static const String joinRequestsCollection = 'joinRequests';
  static const String notificationsCollection = 'notifications';
  static const String reportsCollection = 'reports';

  // ─── User Roles ────────────────────────────────────────────────────
  static const String rolePublisher = 'publisher';
  static const String roleSubscriber = 'subscriber';
  static const String roleAdmin = 'admin';

  // ─── Account Statuses ──────────────────────────────────────────────
  static const String statusActive = 'active';
  static const String statusSuspended = 'suspended';
  static const String statusPendingApproval = 'pendingApproval';

  // ─── Channel Visibility ────────────────────────────────────────────
  static const String visibilityPublic = 'public';
  static const String visibilityPrivate = 'private';

  // ─── Membership Statuses ───────────────────────────────────────────
  static const String memberActive = 'active';
  static const String memberPending = 'pending';
  static const String memberRemoved = 'removed';
  static const String memberBanned = 'banned';

  // ─── Message Types ─────────────────────────────────────────────────
  static const String messageText = 'text';
  static const String messageImage = 'image';
  static const String messageFile = 'file';
  static const String messageSystem = 'system';

  // ─── Join Request Statuses ─────────────────────────────────────────
  static const String requestPending = 'pending';
  static const String requestApproved = 'approved';
  static const String requestRejected = 'rejected';

  // ─── Report Statuses ───────────────────────────────────────────────
  static const String reportPending = 'pending';
  static const String reportReviewed = 'reviewed';
  static const String reportResolved = 'resolved';
  static const String reportDismissed = 'dismissed';

  // ─── Target Types ──────────────────────────────────────────────────
  static const String targetChannel = 'channel';
  static const String targetGroup = 'group';
  static const String targetMessage = 'message';
  static const String targetUser = 'user';

  // ─── Pagination ────────────────────────────────────────────────────
  static const int messagesPerPage = 20;
  static const int membersPerPage = 20;
  static const int channelsPerPage = 15;
  static const int searchResultsPerPage = 15;

  // ─── Validation Limits ─────────────────────────────────────────────
  static const int maxDisplayNameLength = 50;
  static const int minDisplayNameLength = 2;
  static const int maxUsernameLength = 30;
  static const int minUsernameLength = 3;
  static const int maxChannelNameLength = 100;
  static const int maxGroupNameLength = 100;
  static const int maxDescriptionLength = 500;
  static const int maxMessageLength = 5000;
  static const int minPasswordLength = 8;
}
