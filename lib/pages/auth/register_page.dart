// lib/pages/auth/register_page.dart

import 'package:flutter/material.dart';
import '../../services/api_service.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({Key? key}) : super(key: key);

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();

  String _fName = '';
  String _nName = '';
  String _email = '';
  String _pass = '';
  String _addr = '';
  String _tel = '';
  String _mType = 'STUDENT'; // 默認學生

  bool _isLoading = false;

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();

    setState(() => _isLoading = true);

    try {
      final result = await ApiService.register(
        fName: _fName,
        nName: _nName,
        email: _email,
        password: _pass,
        address: _addr,
        tel: _tel,
        mType: _mType,
      );

      if (mounted) {
        if (result['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result['message'] ?? '註冊成功'),
              backgroundColor: Colors.green,
            ),
          );
          Navigator.pop(context);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result['message'] ?? '註冊失敗'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('錯誤: $e'),
            backgroundColor: Colors.red,
          ),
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
      appBar: AppBar(title: const Text('註冊')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              // 姓
              TextFormField(
                decoration: const InputDecoration(labelText: '姓'),
                validator: (v) => v!.isEmpty ? '請輸入姓' : null,
                onSaved: (v) => _fName = v!,
              ),
              const SizedBox(height: 16),

              // 名
              TextFormField(
                decoration: const InputDecoration(labelText: '名'),
                validator: (v) => v!.isEmpty ? '請輸入名' : null,
                onSaved: (v) => _nName = v!,
              ),
              const SizedBox(height: 16),

              // Email
              TextFormField(
                decoration: const InputDecoration(labelText: 'Email'),
                keyboardType: TextInputType.emailAddress,
                validator: (v) => v!.isEmpty || !v.contains('@') ? '請輸入有效 Email' : null,
                onSaved: (v) => _email = v!,
              ),
              const SizedBox(height: 16),

              // 密碼
              TextFormField(
                decoration: const InputDecoration(labelText: '密碼'),
                obscureText: true,
                validator: (v) => v!.length < 6 ? '密碼至少 6 個字符' : null,
                onSaved: (v) => _pass = v!,
              ),
              const SizedBox(height: 16),

              // 地址
              TextFormField(
                decoration: const InputDecoration(labelText: '地址'),
                validator: (v) => v!.isEmpty ? '請輸入地址' : null,
                onSaved: (v) => _addr = v!,
              ),
              const SizedBox(height: 16),

              // 電話
              TextFormField(
                decoration: const InputDecoration(labelText: '電話'),
                keyboardType: TextInputType.phone,
                validator: (v) => v!.isEmpty ? '請輸入電話' : null,
                onSaved: (v) => _tel = v!,
              ),
              const SizedBox(height: 16),

              // 身份選擇
              DropdownButtonFormField<String>(
                value: _mType,
                decoration: const InputDecoration(labelText: '身份'),
                items: const [
                  DropdownMenuItem(value: 'STUDENT', child: Text('學生')),
                  DropdownMenuItem(value: 'TEACHER', child: Text('老師')),
                ],
                onChanged: (v) => setState(() => _mType = v!),
              ),
              const SizedBox(height: 32),

              // 註冊按鈕
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _register,
                  child: _isLoading
                      ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                      : const Text('註冊'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}