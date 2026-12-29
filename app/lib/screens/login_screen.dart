import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_controller.dart';
import '../theme.dart';
import '../widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.controller,
    this.subtitle,
    this.askUsername = true,
    this.onBack,
  });

  final AppController controller;
  final String? subtitle;
  final bool askUsername;
  final VoidCallback? onBack;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.store.username;
    _user.text = (saved != null && saved.trim().isNotEmpty)
        ? saved.trim()
        : (widget.controller.status?.user ?? '');
  }

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _user.text.trim().isEmpty
        ? (widget.controller.status?.user ?? '')
        : _user.text.trim();
    if (username.isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter the Linux username and password');
      return;
    }
    _user.text = username;
    setState(() => _error = null);
    try {
      await widget.controller.login(username, _password.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.controller.status;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign in'),
        leading: widget.onBack == null
            ? null
            : IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: widget.onBack,
              ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: LinkPanel(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'LanLink',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.subtitle ??
                        (status == null
                            ? 'Linux account on this WiFi'
                            : '${status.hostname}  ·  ${status.user}'),
                    style: const TextStyle(color: linkSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 20),
                  if (widget.askUsername) ...[
                    TextField(
                      key: const Key('login-username'),
                      controller: _user,
                      decoration: const InputDecoration(labelText: 'Username'),
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    key: const Key('login-password'),
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                    textCapitalization: TextCapitalization.none,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: linkDanger, fontSize: 13)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    key: const Key('login-submit'),
                    onPressed: widget.controller.busy ? null : _submit,
                    child: Text(widget.controller.busy ? 'Signing in…' : 'Sign in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
