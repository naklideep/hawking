import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/chat_service.dart';
import '../../models/message_model.dart';
import '../../models/user_model.dart';
import '../../widgets/custom_avatar.dart';
import '../../widgets/message_bubble.dart';

class PrivateChatScreen extends StatefulWidget {
  final String otherUserId;

  const PrivateChatScreen({super.key, required this.otherUserId});

  @override
  State<PrivateChatScreen> createState() => _PrivateChatScreenState();
}

class _PrivateChatScreenState extends State<PrivateChatScreen> {
  final _messageController = TextEditingController();
  final _chatService = ChatService();
  final _authService = AuthService();

  UserModel? _otherUser;
  String? _conversationId;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initConversation();
  }

  void _initConversation() async {
    final currentUser = context.read<AuthProvider>().userModel;
    if (currentUser == null) return;

    final other = await _authService.getUserProfile(widget.otherUserId);
    if (other != null) {
      final convId = await _chatService.getOrCreateConversation(
        currentUser: currentUser,
        otherUser: other,
      );
      setState(() {
        _otherUser = other;
        _conversationId = convId;
        _isLoading = false;
      });
    } else {
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  void _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _conversationId == null || _otherUser == null) return;

    final currentUser = context.read<AuthProvider>().userModel;
    if (currentUser == null) return;

    _messageController.clear();
    await _chatService.sendPrivateMessage(
      conversationId: _conversationId!,
      sender: currentUser,
      recipient: _otherUser!,
      content: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<AuthProvider>().userModel;

    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_otherUser == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('User not found')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CustomAvatar(
              name: _otherUser!.displayName,
              imageUrl: _otherUser!.photoURL,
              radius: 18,
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_otherUser!.displayName, style: const TextStyle(fontSize: 16)),
                Text(
                  '@${_otherUser!.username}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<MessageModel>>(
              stream: _chatService.streamConversationMessages(_conversationId!),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final messages = snapshot.data ?? [];
                if (messages.isEmpty) {
                  return const Center(child: Text('Start a conversation!'));
                }

                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isMe = msg.senderId == currentUser?.uid;
                    return MessageBubble(message: msg, isMe: isMe);
                  },
                );
              },
            ),
          ),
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
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    color: Theme.of(context).colorScheme.primary,
                    onPressed: _sendMessage,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
