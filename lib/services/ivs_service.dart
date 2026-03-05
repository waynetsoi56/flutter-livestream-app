// services/ivs_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';

// 頻道模型
class Channel {
  final String id;
  final String name;
  final String playbackUrl;
  final String? arn;
  final String? ingestEndpoint;
  final bool isLive;
  final String? latencyMode;
  final String? activeChatRoomId;  // 新增：當前活躍的聊天室 ID

  Channel({
    required this.id,
    required this.name,
    required this.playbackUrl,
    this.arn,
    this.ingestEndpoint,
    this.isLive = false,
    this.latencyMode,
    this.activeChatRoomId,
  });

  factory Channel.fromJson(Map<String, dynamic> json) {
    return Channel(
      id: json['id'] ?? '',
      name: json['name'] ?? '未命名頻道',
      playbackUrl: json['playbackUrl'] ?? '',
      arn: json['arn'],
      ingestEndpoint: json['ingestEndpoint'],
      isLive: json['isLive'] ?? false,
      latencyMode: json['latencyMode'],
      activeChatRoomId: json['activeChatRoomId'],
    );
  }

  // 從 Firestore 創建 (用於同步 Firebase 數據)
  factory Channel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>?;
    if (data == null) {
      throw Exception('Document data is null');
    }
    return Channel(
      id: doc.id,
      name: data['name'] ?? '未命名頻道',
      playbackUrl: data['playbackUrl'] ?? '',
      arn: data['arn'],
      ingestEndpoint: data['ingestEndpoint'],
      isLive: data['isLive'] ?? false,
      latencyMode: data['latencyMode'],
      activeChatRoomId: data['activeChatRoomId'],
    );
  }

  // 轉換為 Map (用於保存到 Firestore)
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'playbackUrl': playbackUrl,
      'arn': arn,
      'ingestEndpoint': ingestEndpoint,
      'isLive': isLive,
      'latencyMode': latencyMode,
      'activeChatRoomId': activeChatRoomId,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  // 複製並修改某些屬性
  Channel copyWith({
    String? id,
    String? name,
    String? playbackUrl,
    String? arn,
    String? ingestEndpoint,
    bool? isLive,
    String? latencyMode,
    String? activeChatRoomId,
  }) {
    return Channel(
      id: id ?? this.id,
      name: name ?? this.name,
      playbackUrl: playbackUrl ?? this.playbackUrl,
      arn: arn ?? this.arn,
      ingestEndpoint: ingestEndpoint ?? this.ingestEndpoint,
      isLive: isLive ?? this.isLive,
      latencyMode: latencyMode ?? this.latencyMode,
      activeChatRoomId: activeChatRoomId ?? this.activeChatRoomId,
    );
  }
}

// IVS API 服務
class IVSApiService {
  static const String apiUrl =
      'https://xrgoia7scd.execute-api.ap-northeast-1.amazonaws.com/default/getIVSChannels';
  
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // 獲取頻道列表（從 AWS API）
  static Future<List<Channel>> fetchChannels() async {
    try {
      final response = await http.get(
        Uri.parse(apiUrl),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          final List<dynamic> channelList = data['channels'] ?? [];
          final channels = channelList.map((json) => Channel.fromJson(json)).toList();
          
          // 同步到 Firebase (可選，用於保持數據一致性)
          await _syncChannelsToFirebase(channels);
          
          return channels;
        }
        throw Exception(data['error'] ?? '獲取頻道失敗');
      } else {
        throw Exception('HTTP ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('無法連接到伺服器: $e');
    }
  }

  // 同步頻道數據到 Firebase（保持 AWS 和 Firebase 數據一致）
  static Future<void> _syncChannelsToFirebase(List<Channel> channels) async {
    try {
      final batch = _firestore.batch();
      
      for (var channel in channels) {
        final docRef = _firestore.collection('channels').doc(channel.id);
        
        // 檢查是否已存在，如果存在則合併數據（保留 Firebase 特有的字段如 activeChatRoomId）
        final docSnapshot = await docRef.get();
        if (docSnapshot.exists) {
          // 只更新 AWS 相關的字段，保留 Firebase 的聊天室數據
          batch.update(docRef, {
            'name': channel.name,
            'playbackUrl': channel.playbackUrl,
            'arn': channel.arn,
            'ingestEndpoint': channel.ingestEndpoint,
            'latencyMode': channel.latencyMode,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } else {
          // 新頻道，創建完整文檔
          batch.set(docRef, channel.toMap());
        }
      }
      
      await batch.commit();
    } catch (e) {
      print('同步頻道到 Firebase 失敗: $e');
      // 不拋出異常，因為同步失敗不應該影響主要功能
    }
  }

  // 從 Firebase 獲取頻道（包含聊天室信息）
  static Future<List<Channel>> fetchChannelsFromFirebase() async {
    try {
      final snapshot = await _firestore.collection('channels').get();
      return snapshot.docs.map((doc) => Channel.fromFirestore(doc)).toList();
    } catch (e) {
      throw Exception('從 Firebase 獲取頻道失敗: $e');
    }
  }

  // 獲取單個頻道的最新信息（包含聊天室狀態）
  static Future<Channel> getChannelById(String channelId) async {
    try {
      final doc = await _firestore.collection('channels').doc(channelId).get();
      if (!doc.exists) {
        throw Exception('頻道不存在');
      }
      return Channel.fromFirestore(doc);
    } catch (e) {
      throw Exception('獲取頻道信息失敗: $e');
    }
  }

  // 監聽頻道狀態變化（實時更新）
  static Stream<Channel> watchChannel(String channelId) {
    return _firestore
        .collection('channels')
        .doc(channelId)
        .snapshots()
        .map((doc) => Channel.fromFirestore(doc));
  }

  // ========== 聊天室管理功能 ==========

  // 開始直播（創建新聊天室）
  static Future<String> startStreaming(String channelId) async {
    try {
      // 創建新的聊天室 ID
      final newChatRoomId = 'chat_${DateTime.now().millisecondsSinceEpoch}';
      
      // 更新頻道狀態
      await _firestore.collection('channels').doc(channelId).update({
        'isLive': true,
        'activeChatRoomId': newChatRoomId,
        'streamStartTime': FieldValue.serverTimestamp(),
      });

      // 創建聊天室 session 文檔
      await _firestore
          .collection('channels')
          .doc(channelId)
          .collection('chat_sessions')
          .doc(newChatRoomId)
          .set({
        'startTime': FieldValue.serverTimestamp(),
        'channelId': channelId,
        'isActive': true,
      });

      return newChatRoomId;
    } catch (e) {
      throw Exception('開始直播失敗: $e');
    }
  }

  // 結束直播（關閉聊天室）
  static Future<void> stopStreaming(String channelId, String? activeChatRoomId) async {
    try {
      // 更新頻道狀態
      await _firestore.collection('channels').doc(channelId).update({
        'isLive': false,
        'activeChatRoomId': null,
        'streamEndTime': FieldValue.serverTimestamp(),
      });

      // 標記聊天室 session 為已結束
      if (activeChatRoomId != null) {
        await _firestore
            .collection('channels')
            .doc(channelId)
            .collection('chat_sessions')
            .doc(activeChatRoomId)
            .update({
          'endTime': FieldValue.serverTimestamp(),
          'isActive': false,
        });
      }
    } catch (e) {
      throw Exception('結束直播失敗: $e');
    }
  }

  // 發送聊天消息
  static Future<void> sendMessage({
    required String channelId,
    required String chatRoomId,
    required String username,
    required String message,
  }) async {
    try {
      await _firestore
          .collection('channels')
          .doc(channelId)
          .collection('chat_sessions')
          .doc(chatRoomId)
          .collection('messages')
          .add({
        'text': message,
        'username': username,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      throw Exception('發送消息失敗: $e');
    }
  }

  // 獲取聊天室歷史列表
  static Stream<QuerySnapshot> getChatSessions(String channelId) {
    return _firestore
        .collection('channels')
        .doc(channelId)
        .collection('chat_sessions')
        .orderBy('startTime', descending: true)
        .snapshots();
  }

  // 獲取特定聊天室的消息
  static Stream<QuerySnapshot> getChatMessages({
    required String channelId,
    required String chatRoomId,
    int limit = 100,
  }) {
    return _firestore
        .collection('channels')
        .doc(channelId)
        .collection('chat_sessions')
        .doc(chatRoomId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .limit(limit)
        .snapshots();
  }

  // 清理過期的聊天室（可選，用於定期維護）
  static Future<void> cleanupOldChatSessions({
    required String channelId,
    int daysToKeep = 30,
  }) async {
    try {
      final cutoffDate = DateTime.now().subtract(Duration(days: daysToKeep));
      final snapshot = await _firestore
          .collection('channels')
          .doc(channelId)
          .collection('chat_sessions')
          .where('startTime', isLessThan: Timestamp.fromDate(cutoffDate))
          .get();

      final batch = _firestore.batch();
      for (var doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      throw Exception('清理聊天室失敗: $e');
    }
  }
}