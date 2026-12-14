
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/channel_provider.dart';
import '../../utils/helpers.dart';
import '../../utils/validators.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';

class CreateChannelScreen extends StatefulWidget {
  const CreateChannelScreen({super.key});

  @override
  State<CreateChannelScreen> createState() => _CreateChannelScreenState();
}

class _CreateChannelScreenState extends State<CreateChannelScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();

  String _visibility = 'public';
  bool _subscriberMessaging = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _handleCreate() async {
    if (_isLoading) return;

    if (!_formKey.currentState!.validate()) return;

    final user = context.read<AuthProvider>().userModel;

    if (user == null) {
      Helpers.showSnackBar(
        context,
        'Please log in to create a channel.',
        isError: true,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final channelProvider = context.read<ChannelProvider>();

      final channelId = await channelProvider.createChannel(
        name: _nameController.text.trim(),
        description: _descController.text.trim(),
        ownerId: user.uid,
        ownerName: user.displayName,
        visibility: _visibility,
        subscriberMessagingEnabled: _subscriberMessaging,
      );

      if (!mounted) return;

      if (channelId != null) {
        Helpers.showSnackBar(
          context,
          'Channel created successfully!',
        );

        context.replace('/channel/$channelId');
      } else {
        Helpers.showSnackBar(
          context,
          channelProvider.errorMessage ?? 'Failed to create channel',
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        Helpers.showSnackBar(
          context,
          'Failed to create channel. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Channel'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomTextField(
                controller: _nameController,
                label: 'Channel Name',
                hint: 'e.g. Flutter Developers Global',
                prefixIcon: Icons.campaign_outlined,
                validator: Validators.validateChannelName,
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _descController,
                label: 'Description',
                hint: 'What is this channel about?',
                prefixIcon: Icons.description_outlined,
                maxLines: 3,
                validator: Validators.validateDescription,
              ),
              const SizedBox(height: 24),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment<String>(
                    value: 'public',
                    label: Text('Public'),
                    icon: Icon(Icons.public),
                  ),
                  ButtonSegment<String>(
                    value: 'private',
                    label: Text('Private'),
                    icon: Icon(Icons.lock_outline),
                  ),
                ],
                selected: {_visibility},
                onSelectionChanged: (selection) {
                  setState(() {
                    _visibility = selection.first;
                  });
                },
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text('Allow Subscriber Messaging'),
                subtitle: const Text(
                  'If turned off, only publishers can post announcements.',
                ),
                value: _subscriberMessaging,
                onChanged: (value) {
                  setState(() {
                    _subscriberMessaging = value;
                  });
                },
              ),
              const SizedBox(height: 32),
              CustomButton(
                text: 'Create Channel',
                isLoading: _isLoading,
                onPressed: _handleCreate,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
