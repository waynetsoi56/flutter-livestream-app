// lib/pages/student/viewer_page.dart (修改版 - 添加檢舉功能)

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../services/ivs_service.dart';

class ViewerPage extends StatefulWidget {
  final Channel channel;

  const ViewerPage({super.key, required this.channel});

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  bool _isLoading = true;
  bool _isLive = false;
  String? _errorMessage;

  // 聊天室相關
  final TextEditingController _messageController = TextEditingController();
  final String _username = 'User${DateTime.now().millisecondsSinceEpoch % 1000}';
  bool _showChat = true;
  String? _activeChatRoomId;
  bool _isCreatingChatRoom = false;
  
  // 🆕 禁言檢查
  bool _isBanned = false;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      _videoController?.dispose();
      _chewieController?.dispose();

      _videoController = VideoPlayerController.networkUrl(
        Uri.parse(widget.channel.playbackUrl),
      );
      await _videoController!.initialize();

      _chewieController = ChewieController(
        videoPlayerController: _videoController!,
        autoPlay: true,
        looping: false,
        aspectRatio: 16 / 9,
        allowFullScreen: true,
        allowMuting: true,
        showControls: true,
        showOptions: false,
        materialProgressColors: ChewieProgressColors(
          playedColor: Colors.red,
          handleColor: Colors.red,
          backgroundColor: Colors.white24,
          bufferedColor: Colors.white38,
        ),
      );

      setState(() {
        _isLoading = false;
        _isLive = true;
      });

      await _ensureChatRoomExists();
      await _checkIfBanned(); // 🆕 檢查是否被禁言

    } catch (e) {
      setState(() {
        _isLoading = false;
        _isLive = false;
        _errorMessage = '主播未開播';
      });
    }
  }

  Future<void> _ensureChatRoomExists() async {
    if (_isCreatingChatRoom) return;

    try {
      _isCreatingChatRoom = true;

      final channel = await IVSApiService.getChannelById(widget.channel.id);

      if (channel.activeChatRoomId != null) {
        final isActive = await _checkChatRoomActive(
          widget.channel.id,
          channel.activeChatRoomId!,
        );

        if (isActive) {
          setState(() {
            _activeChatRoomId = channel.activeChatRoomId;
          });
          print('使用現有活躍聊天室: ${channel.activeChatRoomId}');
        } else {
          print('舊聊天室已過期,創建新的...');
          await _createNewChatRoom();
        }
      } else {
        print('沒有聊天室,正在創建...');
        await _createNewChatRoom();
      }
    } catch (e) {
      print('檢查/創建聊天室失敗: $e');
    } finally {
      _isCreatingChatRoom = false;
    }
  }

  Future<bool> _checkChatRoomActive(String channelId, String chatRoomId) async {
    try {
      final sessionDoc = await FirebaseFirestore.instance
          .collection('channels')
          .doc(channelId)
          .collection('chat_sessions')
          .doc(chatRoomId)
          .get();

      if (!sessionDoc.exists) return false;

      final data = sessionDoc.data() as Map<String, dynamic>?;
      final isActive = data?['isActive'] ?? false;

      final startTime = data?['startTime'] as Timestamp?;
      if (startTime != null) {
        final now = DateTime.now();
        final sessionStart = startTime.toDate();
        final duration = now.difference(sessionStart);

        if (duration.inHours > 6) {
          print('聊天室已超過 6 小時,視為不活躍');
          await sessionDoc.reference.update({
            'isActive': false,
            'endTime': FieldValue.serverTimestamp(),
          });
          return false;
        }
      }

      return isActive;
    } catch (e) {
      print('檢查聊天室狀態失敗: $e');
      return false;
    }
  }

  Future<void> _createNewChatRoom() async {
    try {
      final channel = await IVSApiService.getChannelById(widget.channel.id);
      if (channel.activeChatRoomId != null) {
        await _closeChatRoom(widget.channel.id, channel.activeChatRoomId!);
      }

      final chatRoomId = await IVSApiService.startStreaming(widget.channel.id);
      setState(() {
        _activeChatRoomId = chatRoomId;
        _isBanned = false; // 新聊天室重置禁言狀態
      });
      print('新聊天室已創建: $chatRoomId');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('聊天室已啟動'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      print('創建聊天室失敗: $e');
    }
  }

  Future<void> _closeChatRoom(String channelId, String chatRoomId) async {
    try {
      await FirebaseFirestore.instance
          .collection('channels')
          .doc(channelId)
          .collection('chat_sessions')
          .doc(chatRoomId)
          .update({
        'isActive': false,
        'endTime': FieldValue.serverTimestamp(),
      });
      print('已關閉舊聊天室: $chatRoomId');
    } catch (e) {
      print('關閉舊聊天室失敗: $e');
    }
  }

  // 🆕 檢查是否被禁言
  Future<void> _checkIfBanned() async {
    if (_activeChatRoomId == null) return;

    try {
      final bannedDoc = await FirebaseFirestore.instance
          .collection('channels')
          .doc(widget.channel.id)
          .collection('chat_sessions')
          .doc(_activeChatRoomId)
          .collection('banned_users')
          .doc(_username)
          .get();

      setState(() {
        _isBanned = bannedDoc.exists;
      });

      if (_isBanned && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('您在本場直播中已被禁言'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      print('檢查禁言狀態失敗: $e');
    }
  }

  // 🆕 檢舉訊息
  Future<void> _reportMessage(String messageId, String messageText, String reportedUsername) async {
    if (_activeChatRoomId == null) return;

    try {
      // 1. 記錄檢舉
      final reportRef = FirebaseFirestore.instance
          .collection('channels')
          .doc(widget.channel.id)
          .collection('reports')
          .doc();

      await reportRef.set({
        'sessionId': _activeChatRoomId,
        'messageId': messageId,
        'messageText': messageText,
        'reportedUsername': reportedUsername,
        'reportedBy': _username,
        'timestamp': FieldValue.serverTimestamp(),
        'channelName': widget.channel.name,
      });

      // 2. 標記訊息為已檢舉
      await FirebaseFirestore.instance
          .collection('channels')
          .doc(widget.channel.id)
          .collection('chat_sessions')
          .doc(_activeChatRoomId)
          .collection('messages')
          .doc(messageId)
          .update({
        'reported': true,
        'reportCount': FieldValue.increment(1),
      });

      // 3. 禁言該用戶(本場直播)
      await FirebaseFirestore.instance
          .collection('channels')
          .doc(widget.channel.id)
          .collection('chat_sessions')
          .doc(_activeChatRoomId)
          .collection('banned_users')
          .doc(reportedUsername)
          .set({
        'bannedAt': FieldValue.serverTimestamp(),
        'reason': '被檢舉',
        'reportedBy': _username,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('檢舉成功,該用戶已被禁言'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('檢舉失敗: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _sendMessage() {
    if (_messageController.text.trim().isEmpty) return;
    
    if (_isBanned) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('您已被禁言,無法發送訊息'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_activeChatRoomId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('聊天室未開啟')),
      );
      return;
    }

    FirebaseFirestore.instance
        .collection('channels')
        .doc(widget.channel.id)
        .collection('chat_sessions')
        .doc(_activeChatRoomId)
        .collection('messages')
        .add({
      'text': _messageController.text.trim(),
      'timestamp': FieldValue.serverTimestamp(),
      'username': _username,
      'reported': false, // 🆕
      'reportCount': 0,  // 🆕
    });

    _messageController.clear();
  }

  @override
  void dispose() {
    _videoController?.dispose();
    _chewieController?.dispose();
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Row(
          children: [
            if (_isLive) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: Colors.white),
                    SizedBox(width: 4),
                    Text('LIVE',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(widget.channel.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_showChat ? Icons.chat : Icons.chat_bubble_outline,
                color: Colors.white),
            onPressed: () => setState(() => _showChat = !_showChat),
            tooltip: _showChat ? '隱藏聊天室' : '顯示聊天室',
          ),
          IconButton(
            icon: const Icon(Icons.history, color: Colors.white),
            onPressed: () => _showChatHistory(),
            tooltip: '聊天歷史',
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _initPlayer,
          ),
        ],
      ),
      body: Column(
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: _buildPlayer(),
          ),
          Expanded(
            child: _showChat ? _buildChatRoom() : _buildStreamerInfo(),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayer() {
    if (_isLoading) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 12),
              Text('載入中...', style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null || !_isLive) {
      return Container(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.tv_off, size: 48, color: Colors.grey[600]),
              const SizedBox(height: 12),
              Text(
                _errorMessage ?? '主播未開播',
                style: TextStyle(color: Colors.grey[400], fontSize: 16),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _initPlayer,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('重試'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.deepPurple,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Chewie(controller: _chewieController!);
  }

  Widget _buildChatRoom() {
    if (_activeChatRoomId == null) {
      return Container(
        color: const Color(0xFF1a1a2e),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: Colors.deepPurple),
              const SizedBox(height: 16),
              Text(
                '正在啟動聊天室...',
                style: TextStyle(color: Colors.grey[400], fontSize: 16),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFF1a1a2e),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.3),
              border: const Border(
                  bottom: BorderSide(color: Colors.white12, width: 0.5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.chat_bubble, size: 16, color: Colors.white54),
                const SizedBox(width: 8),
                const Text('即時聊天',
                    style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.bold,
                        fontSize: 14)),
                const Spacer(),
                // 🆕 禁言狀態提示
                if (_isBanned)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      '已禁言',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('channels')
                  .doc(widget.channel.id)
                  .collection('chat_sessions')
                  .doc(_activeChatRoomId)
                  .collection('messages')
                  .orderBy('timestamp', descending: false)
                  .limitToLast(100)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text('聊天室載入失敗',
                        style: TextStyle(color: Colors.grey[500])),
                  );
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return Center(
                    child: Text('還沒有消息,說點什麼吧!',
                        style: TextStyle(color: Colors.grey[600])),
                  );
                }

                final messages = snapshot.data!.docs;
                return ListView.builder(
                  reverse: false,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final messageDoc = messages[index];
                    final data = messageDoc.data() as Map<String, dynamic>;
                    final text = data['text'] ?? '';
                    final username = data['username'] ?? 'Unknown';
                    final isMe = username == _username;
                    final reported = data['reported'] ?? false;

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 用戶名
                          Text(
                            '$username: ',
                            style: TextStyle(
                              color: isMe ? Colors.amber : Colors.deepPurple[200],
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          // 訊息內容
                          Expanded(
                            child: Text(
                              text,
                              style: TextStyle(
                                color: reported ? Colors.grey : Colors.white,
                                fontSize: 13,
                                decoration: reported 
                                    ? TextDecoration.lineThrough 
                                    : null,
                              ),
                            ),
                          ),
                          // 🆕 檢舉按鈕
                          if (!isMe && !reported)
                            GestureDetector(
                              onTap: () => _showReportDialog(
                                messageDoc.id,
                                text,
                                username,
                              ),
                              child: const Icon(
                                Icons.flag_outlined,
                                size: 16,
                                color: Colors.red,
                              ),
                            ),
                          // 🆕 已檢舉標記
                          if (reported)
                            const Icon(
                              Icons.flag,
                              size: 16,
                              color: Colors.red,
                            ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              border: const Border(top: BorderSide(color: Colors.white12, width: 0.5)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      enabled: !_isBanned, // 🆕 禁言時禁用輸入
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: _isBanned ? '您已被禁言' : '說點什麼...',
                        hintStyle: TextStyle(color: Colors.grey[600]),
                        filled: true,
                        fillColor: _isBanned ? Colors.grey[800] : Colors.grey[900],
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _isBanned ? null : _sendMessage,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _isBanned ? Colors.grey : Colors.deepPurple,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.send, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 🆕 檢舉確認對話框
  void _showReportDialog(String messageId, String messageText, String username) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1a1a2e),
        title: const Text('檢舉訊息', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('確定要檢舉這則訊息嗎?',
                style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '用戶: $username',
                    style: const TextStyle(
                        color: Colors.deepPurple, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '內容: $messageText',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '⚠️ 該用戶將在本場直播中被禁言',
              style: TextStyle(color: Colors.orange, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _reportMessage(messageId, messageText, username);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('確認檢舉'),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamerInfo() {
    return Container(
      color: const Color(0xFF1a1a2e),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.deepPurple,
                child: Text(
                  widget.channel.name.isNotEmpty
                      ? widget.channel.name[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.channel.name,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold)),
                    Text(
                      _isLive ? '直播中' : '未開播',
                      style: TextStyle(
                          color: _isLive ? Colors.green : Colors.grey[500],
                          fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text('頻道 ID: ${widget.channel.id}',
              style: TextStyle(color: Colors.grey[500], fontSize: 12)),
          if (widget.channel.latencyMode != null) ...[
            const SizedBox(height: 4),
            Text(
                '延遲模式: ${widget.channel.latencyMode == "LOW" ? "低延遲" : "標準"}',
                style: TextStyle(color: Colors.grey[500], fontSize: 12)),
          ],
          if (_activeChatRoomId != null) ...[
            const SizedBox(height: 4),
            Text('聊天室 ID: $_activeChatRoomId',
                style: TextStyle(color: Colors.grey[500], fontSize: 12)),
          ],
        ],
      ),
    );
  }

  void _showChatHistory() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1a1a2e),
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  border: const Border(
                      bottom: BorderSide(color: Colors.white12, width: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.history, color: Colors.white70),
                    const SizedBox(width: 12),
                    const Text(
                      '聊天歷史',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('channels')
                      .doc(widget.channel.id)
                      .collection('chat_sessions')
                      .orderBy('startTime', descending: true)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                        child: Text('載入失敗',
                            style: TextStyle(color: Colors.white70)),
                      );
                    }
                    if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                      return const Center(
                        child: Text('暫無歷史記錄',
                            style: TextStyle(color: Colors.white70)),
                      );
                    }

                    final sessions = snapshot.data!.docs;
                    return ListView.builder(
                      controller: scrollController,
                      itemCount: sessions.length,
                      itemBuilder: (context, index) {
                        final session = sessions[index];
                        final data = session.data() as Map<String, dynamic>;
                        final startTime = data['startTime'] as Timestamp?;
                        final isActive = data['isActive'] ?? false;

                        return ListTile(
                          leading: Icon(
                            isActive ? Icons.circle : Icons.circle_outlined,
                            color: isActive ? Colors.green : Colors.grey,
                            size: 12,
                          ),
                          title: Text(
                            startTime != null
                                ? '直播時間: ${_formatTimestamp(startTime)}'
                                : '直播記錄',
                            style: const TextStyle(color: Colors.white),
                          ),
                          subtitle: Text(
                            isActive ? '進行中' : '已結束',
                            style: TextStyle(
                                color: isActive ? Colors.green : Colors.grey),
                          ),
                          trailing: const Icon(Icons.chevron_right,
                              color: Colors.white54),
                          onTap: () {
                            Navigator.pop(context);
                            _viewSessionChat(session.id);
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _viewSessionChat(String sessionId) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1a1a2e),
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  border: const Border(
                      bottom: BorderSide(color: Colors.white12, width: 0.5)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white70),
                      onPressed: () {
                        Navigator.pop(context);
                        _showChatHistory();
                      },
                    ),
                    const Text(
                      '聊天記錄',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('channels')
                      .doc(widget.channel.id)
                      .collection('chat_sessions')
                      .doc(sessionId)
                      .collection('messages')
                      .orderBy('timestamp', descending: false)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                        child: Text('載入失敗',
                            style: TextStyle(color: Colors.white70)),
                      );
                    }
                    if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                      return const Center(
                        child: Text('此場次暫無聊天記錄',
                            style: TextStyle(color: Colors.white70)),
                      );
                    }

                    final messages = snapshot.data!.docs;
                    return ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final data =
                        messages[index].data() as Map<String, dynamic>;
                        final text = data['text'] ?? '';
                        final username = data['username'] ?? 'Unknown';
                        final timestamp = data['timestamp'] as Timestamp?;
                        final reported = data['reported'] ?? false;

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    username,
                                    style: TextStyle(
                                      color: Colors.deepPurple[200],
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  if (timestamp != null) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      _formatMessageTime(timestamp),
                                      style: TextStyle(
                                        color: Colors.grey[600],
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                  if (reported) ...[
                                    const SizedBox(width: 8),
                                    const Icon(Icons.flag, 
                                        size: 12, color: Colors.red),
                                    const Text(
                                      '已檢舉',
                                      style: TextStyle(
                                        color: Colors.red,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                text,
                                style: TextStyle(
                                  color: reported ? Colors.grey : Colors.white,
                                  fontSize: 13,
                                  decoration: reported 
                                      ? TextDecoration.lineThrough 
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _formatTimestamp(Timestamp timestamp) {
    final date = timestamp.toDate();
    return '${date.year}/${date.month}/${date.day} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }

  String _formatMessageTime(Timestamp timestamp) {
    final date = timestamp.toDate();
    return '${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }
}