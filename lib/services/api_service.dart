// 路徑: lib/services/api_service.dart
// 🚨 完全刪除舊文件，創建新文件，複製以下完整代碼

import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../config/database.dart';

class ApiService {
  static const Duration _timeout = Duration(seconds: 15);

  static String ivsLambdaUrl =
      'https://qijrflbvqwcttx34oplfyqkspq0ghplf.lambda-url.ap-northeast-1.on.aws';

  static void setIVSLambdaUrl(String url) {
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    ivsLambdaUrl = url;
  }

  // ══════════════════════════════════════════════════════════════
  // 1. 登入
  // ══════════════════════════════════════════════════════════════
  static Future<Map<String, dynamic>> login({
    required String username,
    required String password,
    String userType = 'auto',
  }) async {
    try {
      final response = await http.post(
        Uri.parse(DatabaseConfig.getLoginUrl()),
        body: {'username': username, 'password': password, 'userType': userType},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return {'success': false, 'message': 'HTTP ${response.statusCode}'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  // ══════════════════════════════════════════════════════════════
  // 2. 管理員登入
  // ══════════════════════════════════════════════════════════════
  static Future<Map<String, dynamic>> adminLogin({
    required String username,
    required String password
  }) async {
    return login(username: username, password: password, userType: 'ADMIN');
  }

  // ══════════════════════════════════════════════════════════════
  // 3. 註冊 - 使用 EMAIL 創建 Channel
  // ══════════════════════════════════════════════════════════════
  static Future<Map<String, dynamic>> register({
    required String fName,
    required String nName,
    required String email,
    required String password,
    required String address,
    required String tel,
    required String mType,
  }) async {
    try {
      debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
      debugPrint('📝 註冊: $email ($mType)');

      final response = await http.post(
        Uri.parse(DatabaseConfig.getRegisterUrl()),
        body: {
          'fName': fName,
          'nName': nName,
          'email': email,
          'password': password,
          'address': address,
          'tel': tel,
          'mType': mType,
          'loginMethod': 'SYSTEM'
        },
      ).timeout(_timeout);

      if (response.statusCode != 200) {
        return {'success': false, 'message': 'HTTP ${response.statusCode}'};
      }

      final data = jsonDecode(response.body);
      final registerSuccess = data['success'] == true;

      if (!registerSuccess) {
        return {'success': false, 'message': data['message'] ?? '註冊失敗'};
      }

      debugPrint('✅ 註冊成功');

      // 老師創建 Channel
      if (mType == 'TEACHER') {
        try {
          // 🔧 使用 EMAIL 創建 Channel 名稱（移除特殊字符）
          final channelName = email.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
          final displayName = '$fName $nName';

          debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
          debugPrint('🎥 創建 Channel');
          debugPrint('   Email: $email');
          debugPrint('   Channel 名: $channelName');
          debugPrint('   顯示名: $displayName');

          final channelData = await createIVSChannel(
            channelName: channelName,
            region: 'ap-northeast-1',
            latencyMode: 'LOW',
          );

          await _saveChannelToFirebase(
            channelData: channelData,
            teacherEmail: email,
            teacherName: displayName,
          );

          debugPrint('✅ Channel 創建成功');

          return {
            'success': true,
            'message': '註冊成功！直播頻道已創建',
            'channelCreated': true,
            'channelId': channelData['channelId'],
          };
        } catch (e) {
          debugPrint('❌ Channel 創建失敗: $e');
          return {
            'success': true,
            'message': '註冊成功，但頻道創建失敗\n$e',
            'channelCreated': false,
          };
        }
      }

      return {'success': true, 'message': '註冊成功'};

    } catch (e) {
      return {'success': false, 'message': '註冊失敗: $e'};
    }
  }

  // ══════════════════════════════════════════════════════════════
  // IVS Channel 功能
  // ══════════════════════════════════════════════════════════════

  static Future<Map<String, dynamic>> createIVSChannel({
    required String channelName,
    String region = 'ap-northeast-1',
    String latencyMode = 'LOW',
  }) async {
    try {
      final url = '$ivsLambdaUrl/create-channel';

      debugPrint('📡 API: $url');
      debugPrint('   Name: $channelName');

      final response = await http.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'channelName': channelName,
          'latencyMode': latencyMode,
          'region': region,
        }),
      ).timeout(const Duration(seconds: 30));

      debugPrint('   Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          return {
            'channelArn': data['data']['channel']['arn'],
            'channelId': data['data']['channel']['arn'].split('/').last,
            'playbackUrl': data['data']['channel']['playbackUrl'],
            'ingestEndpoint': data['data']['streamKey']['ingestEndpoint'],
            'streamKeyArn': data['data']['streamKey']['arn'],
            'streamKeyValue': data['data']['streamKey']['value'],
            'channelName': channelName,
            'region': region,
            'latencyMode': latencyMode,
          };
        }
      }
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    } catch (e) {
      rethrow;
    }
  }

  static Future<void> _saveChannelToFirebase({
    required Map<String, dynamic> channelData,
    required String teacherEmail,
    required String teacherName,
  }) async {
    await FirebaseFirestore.instance
        .collection('channels')
        .doc(channelData['channelId'])
        .set({
      'id': channelData['channelId'],
      'name': channelData['channelName'],
      'displayName': teacherName,
      'playbackUrl': channelData['playbackUrl'],
      'arn': channelData['channelArn'],
      'ingestEndpoint': channelData['ingestEndpoint'],
      'streamKeyArn': channelData['streamKeyArn'],
      'streamKeyValue': channelData['streamKeyValue'],
      'latencyMode': channelData['latencyMode'],
      'region': channelData['region'],
      'isLive': false,
      'activeChatRoomId': null,
      'teacherEmail': teacherEmail,
      'teacherName': teacherName,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<List<Map<String, dynamic>>> getIVSChannels({
    String region = 'ap-northeast-1',
  }) async {
    final response = await http.get(
      Uri.parse('$ivsLambdaUrl/list-channels?region=$region'),
      headers: {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data['success'] == true) {
        return List<Map<String, dynamic>>.from(data['data'] ?? []);
      }
    }
    return [];
  }

  static Future<bool> deleteIVSChannel(String channelArn, {
    String region = 'ap-northeast-1',
  }) async {
    try {
      final response = await http.delete(
        Uri.parse('$ivsLambdaUrl/delete-channel/${Uri.encodeComponent(channelArn)}?region=$region'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final channelId = channelArn.split('/').last;
        await FirebaseFirestore.instance.collection('channels').doc(channelId).delete();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> getTeacherChannel(String teacherEmail) async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('channels')
          .where('teacherEmail', isEqualTo: teacherEmail)
          .limit(1)
          .get();

      if (snapshot.docs.isNotEmpty) {
        return snapshot.docs.first.data();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════
  // 課程相關
  // ══════════════════════════════════════════════════════════════

  static Future<double> getWalletBalance(String memberId) async {
    try {
      final response = await http.post(
        Uri.parse(DatabaseConfig.getWalletUrl()),
        body: {'mId': memberId},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return double.tryParse(data['balance'].toString()) ?? 0.0;
        }
      }
    } catch (e) {
      debugPrint("Balance error: $e");
    }
    return 0.0;
  }

  static Future<List<dynamic>> getAllCourses() async {
    try {
      final response = await http.get(Uri.parse(DatabaseConfig.getCoursesUrl())).timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['courses'] ?? [];
      }
    } catch (e) {
      debugPrint("Courses error: $e");
    }
    return [];
  }

  static Future<List<dynamic>> getStudentCourses(String mId) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/get_my_courses.php?mId=$mId';
      final response = await http.get(Uri.parse(url)).timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['courses'] ?? [];
      }
    } catch (e) {
      debugPrint("Student courses error: $e");
    }
    return [];
  }

  static Future<List<dynamic>> getTeacherCourses(String mId) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/get_teacher_courses.php?mId=$mId';
      final response = await http.get(Uri.parse(url)).timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['courses'] ?? [];
      }
    } catch (e) {
      debugPrint("Teacher courses error: $e");
    }
    return [];
  }

  static Future<bool> createCourse(Map<String, dynamic> data) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/create_course.php';
      final response = await http.post(Uri.parse(url), body: data);
      final resData = jsonDecode(response.body);
      return resData['success'] == true;
    } catch (e) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> enrollCourse({
    required String memberId,
    required String courseId,
    required double price,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(DatabaseConfig.enrollUrl()),
        body: {'mId': memberId, 'cId': courseId, 'amount': price.toString()},
      ).timeout(_timeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return {'success': false, 'message': 'Server Error'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  static Future<Map<String, dynamic>> getCourseContent(String cId, String mId) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/get_course_content.php?cId=$cId&mId=$mId';
      final response = await http.get(Uri.parse(url)).timeout(_timeout);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      debugPrint("Content error: $e");
    }
    return {'success': false, 'isEnrolled': false, 'lessons': []};
  }

  static Future<Map<String, dynamic>> testAllUrls() async {
    try {
      final response = await http.get(Uri.parse(DatabaseConfig.baseUrl)).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        return {'success': true, 'workingBaseUrl': DatabaseConfig.baseUrl};
      }
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
    return {'success': false, 'message': 'Failed'};
  }

  // ══════════════════════════════════════════════════════════════
  // 作業相關
  // ══════════════════════════════════════════════════════════════

  static Future<List<dynamic>> getAssignments(String cId, {String? mId}) async {
    try {
      String url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/get_assignments.php?cId=$cId';
      if (mId != null) url += '&mId=$mId';
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['assignments'] ?? [];
      }
    } catch (e) {
      debugPrint("Assignments error: $e");
    }
    return [];
  }

  static Future<bool> createAssignment({
    required String cId,
    required String title,
    required String description,
    required DateTime dueDate,
  }) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/create_assignment.php';
      final response = await http.post(Uri.parse(url), body: {
        'cId': cId,
        'title': title,
        'description': description,
        'dueDate': dueDate.toIso8601String(),
      });
      final data = jsonDecode(response.body);
      return data['success'] == true;
    } catch (e) {
      return false;
    }
  }

  static Future<List<dynamic>> getSubmissions(String aId) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/get_submissions.php?aId=$aId';
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['submissions'] ?? [];
      }
    } catch (e) {
      debugPrint("Submissions error: $e");
    }
    return [];
  }

  static Future<bool> submitAssignment(String aId, String mId, File file) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/submit_assignment.php';
      var request = http.MultipartRequest('POST', Uri.parse(url));
      request.fields['aId'] = aId;
      request.fields['mId'] = mId;
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
      var response = await request.send();
      if (response.statusCode == 200) {
        var respStr = await response.stream.bytesToString();
        var jsonData = jsonDecode(respStr);
        return jsonData['success'] == true;
      }
    } catch (e) {
      debugPrint("Submit error: $e");
    }
    return false;
  }

  static Future<bool> deleteCourse(String cId) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/delete_course.php';
      final response = await http.post(Uri.parse(url), body: {'cId': cId});
      final data = jsonDecode(response.body);
      return data['success'] == true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> addLesson({
    required String cId,
    required String lName,
    required String videoUrl,
    required String duration,
  }) async {
    try {
      final url = '${DatabaseConfig.baseUrl}${DatabaseConfig.projectPath}/api/add_lesson.php';
      final response = await http.post(Uri.parse(url), body: {
        'cId': cId,
        'lName': lName,
        'video': videoUrl,
        'duration': duration,
      });
      final data = jsonDecode(response.body);
      return data['success'] == true;
    } catch (e) {
      return false;
    }
  }
}