class Validators {
  Validators._();

  static String? validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Email address is required';
    }
    final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
    if (!emailRegex.hasMatch(value.trim())) {
      return 'Please enter a valid email address';
    }
    return null;
  }

  static String? validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters';
    }
    return null;
  }

  static String? validateConfirmPassword(String? value, String password) {
    if (value == null || value.isEmpty) {
      return 'Confirm password is required';
    }
    if (value != password) {
      return 'Passwords do not match';
    }
    return null;
  }

  static String? validateDisplayName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Name is required';
    }
    if (value.trim().length < 2 || value.trim().length > 50) {
      return 'Name must be between 2 and 50 characters';
    }
    return null;
  }

  static String? validateUsername(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Username is required';
    }
    final clean = value.trim();
    if (clean.length < 3 || clean.length > 30) {
      return 'Username must be between 3 and 30 characters';
    }
    final usernameRegex = RegExp(r'^[a-zA-Z0-9_]+$');
    if (!usernameRegex.hasMatch(clean)) {
      return 'Only letters, numbers, and underscores allowed';
    }
    return null;
  }

  static String? validateChannelName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Channel name is required';
    }
    if (value.trim().length < 3 || value.trim().length > 100) {
      return 'Channel name must be between 3 and 100 characters';
    }
    return null;
  }

  static String? validateGroupName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Group name is required';
    }
    if (value.trim().length < 2 || value.trim().length > 100) {
      return 'Group name must be between 2 and 100 characters';
    }
    return null;
  }

  static String? validateDescription(String? value) {
    if (value != null && value.trim().length > 500) {
      return 'Description cannot exceed 500 characters';
    }
    return null;
  }

  static String? validateMessage(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Message cannot be empty';
    }
    if (value.length > 5000) {
      return 'Message cannot exceed 5000 characters';
    }
    return null;
  }
}
