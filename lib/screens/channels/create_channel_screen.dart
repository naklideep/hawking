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
    if (!_formKey.currentState!.validate()) return;

    final user = context.read<AuthProvider>().userModel;
    if (user == null) return;

    setState(() => _isLoading = true);

    final channelProvider = context.read<ChannelProvider>();
    final channelId = await channelProvider.createChannel(
      name: _nameController.text.trim(),
      description: _descController.text.trim(),
      ownerId: user.uid,
      ownerName: user.displayName,
      visibility: _visibility,
      subscriberMessagingEnabled: _subscriberMessaging,
    );

    setState(() => _isLoading = false);

    if (channelId != null && mounted) {
      Helpers.showSnackBar(context, 'Channel created successfully!');
      context.replace('/channel/$channelId');
    } else if (mounted) {
      Helpers.showSnackBar(
        context,
        channelProvider.errorMessage ?? 'Failed to create channel',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Channel')),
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
                  ButtonSegment(
                    value: 'public',
                    label: Text('Public'),
                    icon: Icon(Icons.public),
                  ),
                  ButtonSegment(
                    value: 'private',
                    label: Text('Private'),
                    icon: Icon(Icons.lock_outline),
                  ),
                ],
                selected: {_visibility},
                onSelectionChanged: (set) => setState(() => _visibility = set.first),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text('Allow Subscriber Messaging'),
                subtitle: const Text(
                  'If turned off, only publishers can post announcements.',
                ),
                value: _subscriberMessaging,
                onChanged: (val) => setState(() => _subscriberMessaging = val),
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
