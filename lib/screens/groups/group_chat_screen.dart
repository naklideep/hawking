import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/channel_provider.dart';
import '../../services/chat_service.dart';
import '../../models/group_model.dart';
import '../../models/message_model.dart';
import '../../utils/helpers.dart';
import '../../widgets/custom_avatar.dart';
import '../../widgets/message_bubble.dart';

class GroupChatScreen extends StatefulWidget {
  final String groupId;

  const GroupChatScreen({super.key, required this.groupId});

  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  final _messageController = TextEditingController();
  final _chatService = ChatService();

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  void _sendMessage(GroupModel group) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final user = context.read<AuthProvider>().userModel;
    if (user == null) return;

    _messageController.clear();
    await _chatService.sendGroupMessage(
      groupId: group.id,
      sender: user,
      content: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final channelProvider = context.watch<ChannelProvider>();
    final user = auth.userModel;

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return StreamBuilder<GroupModel?>(
      stream: channelProvider.getGroup(widget.groupId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        final group = snapshot.data!;
        final isOwner = group.ownerId == user.uid;

        return StreamBuilder<bool>(
          stream: channelProvider.isGroupMember(group.id, user.uid),
          builder: (context, memberSnap) {
            final isMember = memberSnap.data ?? false;
            final canSend = isOwner || (isMember && group.memberMessagingEnabled);

            return Scaffold(
              appBar: AppBar(
                title: Row(
                  children: [
                    CustomAvatar(name: group.name, imageUrl: group.imageUrl, radius: 18),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(group.name, style: const TextStyle(fontSize: 16)),
                          Text(
                            '${group.memberCount} members',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  PopupMenuButton<String>(
                    onSelected: (val) async {
                      if (val == 'leave') {
                        final confirm = await Helpers.showConfirmDialog(
                          context,
                          title: 'Leave Group',
                          message: 'Are you sure you want to leave ${group.name}?',
                        );
                        if (confirm && context.mounted) {
                          await channelProvider.leaveGroup(group.id, user.uid);
                          if (context.mounted) context.pop();
                        }
                      } else if (val == 'delete') {
                        final confirm = await Helpers.showConfirmDialog(
                          context,
                          title: 'Delete Group',
                          message: 'All messages in this group will be deleted.',
                          isDestructive: true,
                        );
                        if (confirm && context.mounted) {
                          await channelProvider.deleteGroup(group.id);
                          if (context.mounted) context.pop();
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      if (isMember && !isOwner)
                        const PopupMenuItem(value: 'leave', child: Text('Leave Group')),
                      if (isOwner)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete Group', style: TextStyle(color: Colors.red)),
                        ),
                    ],
                  ),
                ],
              ),
              body: Column(
                children: [
                  if (!isMember && !isOwner)
                    Container(
                      padding: const EdgeInsets.all(12),
                      color: Theme.of(context).colorScheme.primaryContainer,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Join this group to participate'),
                          ElevatedButton(
                            onPressed: () => channelProvider.joinGroup(group.id, user),
                            child: const Text('Join Group'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: StreamBuilder<List<MessageModel>>(
                      stream: _chatService.streamGroupMessages(group.id),
                      builder: (context, msgSnap) {
                        if (msgSnap.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator());
                        }

                        final messages = msgSnap.data ?? [];
                        if (messages.isEmpty) {
                          return const Center(
                            child: Text('No group messages yet.'),
                          );
                        }

                        return ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final msg = messages[index];
                            final isMe = msg.senderId == user.uid;
                            return MessageBubble(
                              message: msg,
                              isMe: isMe,
                              onLongPress: (isMe || isOwner)
                                  ? () => _deleteMessage(group.id, msg.id)
                                  : null,
                            );
                          },
                        );
                      },
                    ),
                  ),
                  if (canSend)
                    SafeArea(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          border: Border(
                            top: BorderSide(
                              color: Theme.of(context).dividerTheme.color ?? Colors.grey.shade300,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _messageController,
                                decoration: const InputDecoration(
                                  hintText: 'Type a message...',
                                  border: InputBorder.none,
                                  filled: false,
                                ),
                                textCapitalization: TextCapitalization.sentences,
                                onSubmitted: (_) => _sendMessage(group),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.send),
                              color: Theme.of(context).colorScheme.primary,
                              onPressed: () => _sendMessage(group),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (!isMember)
                    const SizedBox.shrink()
                  else
                    Container(
                      padding: const EdgeInsets.all(12),
                      alignment: Alignment.center,
                      child: Text(
                        'Messaging is disabled for members in this group',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _deleteMessage(String groupId, String messageId) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Delete Message', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(ctx);
                _chatService.deleteMessage(
                  collectionPath: 'groups/$groupId',
                  messageId: messageId,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
