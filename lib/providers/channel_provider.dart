import 'dart:io';
import 'package:flutter/material.dart';
import '../models/channel_model.dart';
import '../models/group_model.dart';
import '../models/user_model.dart';
import '../services/firestore_service.dart';

class ChannelProvider with ChangeNotifier {
  final FirestoreService _firestoreService = FirestoreService();

  bool _isLoading = false;
  String? _errorMessage;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Stream<List<ChannelModel>> getPublicChannels() {
    return _firestoreService.streamPublicChannels();
  }

  Stream<List<ChannelModel>> getPublisherChannels(String ownerId) {
    return _firestoreService.streamPublisherChannels(ownerId);
  }

  Stream<ChannelModel?> getChannel(String channelId) {
    return _firestoreService.streamChannel(channelId);
  }

  Stream<bool> isChannelMember(String channelId, String userId) {
    return _firestoreService.isChannelMember(channelId, userId);
  }

  Future<String?> createChannel({
    required String name,
    required String description,
    required String ownerId,
    required String ownerName,
    String visibility = 'public',
    bool subscriberMessagingEnabled = true,
    bool subscriberInvitationsEnabled = false,
    File? imageFile,
  }) async {
    try {
      _setLoading(true);
      final id = await _firestoreService.createChannel(
        name: name,
        description: description,
        ownerId: ownerId,
        ownerName: ownerName,
        visibility: visibility,
        subscriberMessagingEnabled: subscriberMessagingEnabled,
        subscriberInvitationsEnabled: subscriberInvitationsEnabled,
        imageFile: imageFile,
      );
      _setLoading(false);
      return id;
    } catch (e) {
      _setLoading(false);
      _errorMessage = e.toString();
      return null;
    }
  }

  Future<bool> joinChannel(String channelId, UserModel user) async {
    try {
      await _firestoreService.joinChannel(channelId: channelId, user: user);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> leaveChannel(String channelId, String userId) async {
    try {
      await _firestoreService.leaveChannel(channelId: channelId, userId: userId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteChannel(String channelId) async {
    try {
      await _firestoreService.deleteChannel(channelId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  // Groups
  Stream<List<GroupModel>> getChannelGroups(String channelId) {
    return _firestoreService.streamChannelGroups(channelId);
  }

  Stream<GroupModel?> getGroup(String groupId) {
    return _firestoreService.streamGroup(groupId);
  }

  Stream<bool> isGroupMember(String groupId, String userId) {
    return _firestoreService.isGroupMember(groupId, userId);
  }

  Future<String?> createGroup({
    required String name,
    required String description,
    required String channelId,
    required String ownerId,
    required String ownerName,
    String visibility = 'public',
    bool memberMessagingEnabled = true,
  }) async {
    try {
      _setLoading(true);
      final id = await _firestoreService.createGroup(
        name: name,
        description: description,
        channelId: channelId,
        ownerId: ownerId,
        ownerName: ownerName,
        visibility: visibility,
        memberMessagingEnabled: memberMessagingEnabled,
      );
      _setLoading(false);
      return id;
    } catch (e) {
      _setLoading(false);
      _errorMessage = e.toString();
      return null;
    }
  }

  Future<bool> joinGroup(String groupId, UserModel user) async {
    try {
      await _firestoreService.joinGroup(groupId: groupId, user: user);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> leaveGroup(String groupId, String userId) async {
    try {
      await _firestoreService.leaveGroup(groupId: groupId, userId: userId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteGroup(String groupId) async {
    try {
      await _firestoreService.deleteGroup(groupId);
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  void _setLoading(bool val) {
    _isLoading = val;
    notifyListeners();
  }
}
