import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/channel_provider.dart';
import '../../utils/helpers.dart';
import '../../utils/validators.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';

class CreateGroupScreen extends StatefulWidget {
  final String channelId;

  const CreateGroupScreen({super.key, required this.channelId});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();

  String _visibility = 'public';
  bool _memberMessaging = true;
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
    final groupId = await channelProvider.createGroup(
      name: _nameController.text.trim(),
      description: _descController.text.trim(),
      channelId: widget.channelId,
      ownerId: user.uid,
      ownerName: user.displayName,
      visibility: _visibility,
      memberMessagingEnabled: _memberMessaging,
    );

    setState(() => _isLoading = false);

    if (groupId != null && mounted) {
      Helpers.showSnackBar(context, 'Group created successfully!');
      context.replace('/group/$groupId');
    } else if (mounted) {
      Helpers.showSnackBar(
        context,
        channelProvider.errorMessage ?? 'Failed to create group',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Sub-Group')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomTextField(
                controller: _nameController,
                label: 'Group Name',
                hint: 'e.g. Flutter Mobile Devs',
                prefixIcon: Icons.groups_outlined,
                validator: Validators.validateGroupName,
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _descController,
                label: 'Description',
                hint: 'What is this sub-group focus?',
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
                title: const Text('Allow Member Messaging'),
                subtitle: const Text(
                  'If turned off, only publishers can post in this group.',
                ),
                value: _memberMessaging,
                onChanged: (val) => setState(() => _memberMessaging = val),
              ),
              const SizedBox(height: 32),
              CustomButton(
                text: 'Create Group',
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
