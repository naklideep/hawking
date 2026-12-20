import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/helpers.dart';
import '../../utils/validators.dart';
import '../../widgets/custom_avatar.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  bool _isEditing = false;

  // Side-by-side layout from this width up.
  static const double _wideBreakpoint = 820;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().userModel;
    if (user != null) {
      _nameController.text = user.displayName;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    // The validator was previously never run because there was no Form.
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final auth = context.read<AuthProvider>();
    final newName = _nameController.text.trim();

    // Nothing changed: just leave edit mode, no network call.
    if (newName == auth.userModel?.displayName) {
      setState(() => _isEditing = false);
      return;
    }

    final success = await auth.updateProfile(displayName: newName);

    if (success && mounted) {
      setState(() => _isEditing = false);
      Helpers.showSnackBar(context, 'Profile updated successfully!');
    } else if (mounted) {
      Helpers.showSnackBar(
        context,
        auth.errorMessage ?? 'Update failed',
        isError: true,
      );
    }
  }

  void _toggleEditing(String currentName) {
    FocusScope.of(context).unfocus();
    setState(() {
      _isEditing = !_isEditing;
      if (!_isEditing) {
        _nameController.text = currentName;
        _formKey.currentState?.reset();
      }
    });
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    Helpers.showSnackBar(context, '$label copied');
  }

  Future<void> _signOut(AuthProvider auth) async {
    final confirm = await Helpers.showConfirmDialog(
      context,
      title: 'Sign Out',
      message: 'Are you sure you want to sign out?',
    );
    if (confirm && mounted) {
      await auth.logout();
      if (mounted) context.go('/login');
    }
  }

  // ───────────────────────── Pieces ─────────────────────────

  // Avatar, name, handle and role. Centered, no decoration beyond a hairline.
  Widget _identity(ThemeData theme, dynamic user) {
    final scheme = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outlineVariant, width: 1.5),
          ),
          child: CustomAvatar(
            name: user.displayName,
            imageUrl: user.photoURL,
            radius: 52,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          user.displayName,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 2),
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => _copy('Username', '@${user.username}'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              '@${user.username}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: scheme.outline),
          ),
          child: Text(
            user.role.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionLabel(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.4,
        ),
      ),
    );
  }

  // Display-name editor. Only built while editing.
  Widget _editForm(AuthProvider auth) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CustomTextField(
            controller: _nameController,
            label: 'Display Name',
            prefixIcon: Icons.badge_outlined,
            validator: Validators.validateDisplayName,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: CustomButton(
                  text: 'Cancel',
                  isOutlined: true,
                  onPressed: auth.isLoading
                      ? null
                      : () => _toggleEditing(
                    auth.userModel?.displayName ?? '',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: CustomButton(
                  text: 'Save Changes',
                  isLoading: auth.isLoading,
                  onPressed: _handleSave,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detailsCard(ThemeData theme, dynamic user) {
    final scheme = theme.colorScheme;
    final status = user.accountStatus.toString();
    final isActive = status.toLowerCase() == 'active';

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.email_outlined),
            title: const Text('Email'),
            subtitle: Text(user.email),
            trailing: IconButton(
              tooltip: 'Copy email',
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: () => _copy('Email', user.email),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.verified_outlined),
            title: const Text('Status'),
            subtitle: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isActive ? Colors.green : scheme.error,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    status.toUpperCase(),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text('Member Since'),
            subtitle: Text(Helpers.formatTimestamp(user.createdAt)),
          ),
        ],
      ),
    );
  }

  Widget _details(ThemeData theme, AuthProvider auth, dynamic user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _isEditing
              ? Padding(
            padding: const EdgeInsets.only(bottom: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionLabel(theme, 'Edit profile'),
                _editForm(auth),
              ],
            ),
          )
              : const SizedBox(width: double.infinity),
        ),
        _sectionLabel(theme, 'Account'),
        _detailsCard(theme, user),
        const SizedBox(height: 28),
        CustomButton(
          text: 'Sign Out',
          isOutlined: true,
          icon: Icons.logout,
          onPressed: () => _signOut(auth),
        ),
      ],
    );
  }

  // ───────────────────────── Build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final user = auth.userModel;

    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [
          IconButton(
            tooltip: _isEditing ? 'Cancel editing' : 'Edit profile',
            icon: Icon(_isEditing ? Icons.close : Icons.edit_outlined),
            onPressed: () => _toggleEditing(user.displayName),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= _wideBreakpoint;
            final pad = wide ? 32.0 : 20.0;

            final Widget body = wide
                ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Identity stays in view in its own column.
                SizedBox(
                  width: 300,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _identity(theme, user),
                  ),
                ),
                const SizedBox(width: 40),
                Expanded(child: _details(theme, auth, user)),
              ],
            )
                : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _identity(theme, user),
                const SizedBox(height: 32),
                _details(theme, auth, user),
              ],
            );

            return SingleChildScrollView(
              keyboardDismissBehavior:
              ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.all(pad),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 980 : 560),
                  child: body,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}