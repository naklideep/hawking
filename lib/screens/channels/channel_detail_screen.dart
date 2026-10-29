import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/channel_provider.dart';
import '../../services/chat_service.dart';
import '../../models/channel_model.dart';
import '../../models/message_model.dart';
import '../../utils/helpers.dart';
import '../../widgets/custom_avatar.dart';
import '../../widgets/message_bubble.dart';

class ChannelDetailScreen extends StatefulWidget {
  final String channelId;

  const ChannelDetailScreen({super.key, required this.channelId});

  @override
  State<ChannelDetailScreen> createState() => _ChannelDetailScreenState();
}

class _ChannelDetailScreenState extends State<ChannelDetailScreen> {
  final _messageController = TextEditingController();
  final _chatService = ChatService();

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  void _sendMessage(ChannelModel channel) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final user = context.read<AuthProvider>().userModel;
    if (user == null) return;

    _messageController.clear();
    await _chatService.sendChannelMessage(
      channelId: channel.id,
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

    return StreamBuilder<ChannelModel?>(
      stream: channelProvider.getChannel(widget.channelId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        final channel = snapshot.data!;
        final isOwner = channel.ownerId == user.uid;

        return StreamBuilder<bool>(
          stream: channelProvider.isChannelMember(channel.id, user.uid),
          builder: (context, memberSnap) {
            final isMember = memberSnap.data ?? false;
            final canSend = isOwner || (isMember && channel.subscriberMessagingEnabled);

            return Scaffold(
              appBar: AppBar(
                title: Row(
                  children: [
                    CustomAvatar(name: channel.name, imageUrl: channel.imageUrl, radius: 18),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(channel.name, style: const TextStyle(fontSize: 16)),
                          Text(
                            '${channel.memberCount} members',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.groups_outlined),
                    tooltip: 'Channel Groups',
                    onPressed: () => context.push('/channel/${channel.id}/groups'),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (val) async {
                      if (val == 'leave') {
                        final confirm = await Helpers.showConfirmDialog(
                          context,
                          title: 'Leave Channel',
                          message: 'Are you sure you want to leave ${channel.name}?',
                        );
                        if (confirm && context.mounted) {
                          await channelProvider.leaveChannel(channel.id, user.uid);
                          if (context.mounted) context.pop();
                        }
                      } else if (val == 'delete') {
                        final confirm = await Helpers.showConfirmDialog(
                          context,
                          title: 'Delete Channel',
                          message: 'This action will delete all groups and messages.',
                          isDestructive: true,
                        );
                        if (confirm && context.mounted) {
                          await channelProvider.deleteChannel(channel.id);
                          if (context.mounted) context.pop();
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      if (isMember && !isOwner)
                        const PopupMenuItem(value: 'leave', child: Text('Leave Channel')),
                      if (isOwner)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete Channel', style: TextStyle(color: Colors.red)),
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
                          const Text('Join this channel to receive updates'),
                          ElevatedButton(
                            onPressed: () => channelProvider.joinChannel(channel.id, user),
                            child: const Text('Join'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: StreamBuilder<List<MessageModel>>(
                      stream: _chatService.streamChannelMessages(channel.id),
                      builder: (context, msgSnap) {
                        if (msgSnap.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator());
                        }

                        final messages = msgSnap.data ?? [];
                        if (messages.isEmpty) {
                          return const Center(
                            child: Text('No messages yet. Start the conversation!'),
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
                                  ? () => _showMessageActions(channel, msg, isOwner)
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
                                  hintText: 'Broadcast a message...',
                                  border: InputBorder.none,
                                  filled: false,
                                ),
                                textCapitalization: TextCapitalization.sentences,
                                onSubmitted: (_) => _sendMessage(channel),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.send),
                              color: Theme.of(context).colorScheme.primary,
                              onPressed: () => _sendMessage(channel),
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
                        'Only publisher can send messages in this channel',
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

  void _showMessageActions(ChannelModel channel, MessageModel message, bool isOwner) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            if (isOwner)
              ListTile(
                leading: Icon(message.isPinned ? Icons.push_pin_outlined : Icons.push_pin),
                title: Text(message.isPinned ? 'Unpin Message' : 'Pin Message'),
                onTap: () {
                  Navigator.pop(ctx);
                  _chatService.togglePinMessage(
                    channelId: channel.id,
                    messageId: message.id,
                    isCurrentlyPinned: message.isPinned,
                  );
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Delete Message', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(ctx);
                _chatService.deleteMessage(
                  collectionPath: 'channels/${channel.id}',
                  messageId: message.id,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
