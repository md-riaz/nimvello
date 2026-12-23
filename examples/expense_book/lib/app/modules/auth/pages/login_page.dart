import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../controllers/login_controller.dart';

class LoginPage extends StatefulWidget {
  final LoginController controller;

  const LoginPage({required this.controller, super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  @override
  void dispose() {
    widget.controller.closeTextFields();
    super.dispose();
  }

  void _submit() {
    if (widget.controller.loading.value) return;
    if (widget.controller.validateForm()) widget.controller.login(context);
  }

  @override
  Widget build(BuildContext context) {
    final expired =
        ModalRoute.of(context)?.settings.arguments is SessionExpired;
    return Scaffold(
      appBar: AppBar(title: Text('auth.sign_in'.trans())),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: AutofillGroup(
                  child: Form(
                    key: widget.controller.formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          'auth.welcome_back'.trans(),
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        if (expired) ...[
                          const SizedBox(height: 8),
                          Text('auth.session_ended'.trans()),
                        ],
                        const SizedBox(height: 24),
                        TextFormField(
                          controller: widget.controller.emailController,
                          decoration: InputDecoration(
                            labelText: 'auth.email'.trans(),
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          validator: widget.controller.rules(
                            'email',
                            'required|email',
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: widget.controller.passwordController,
                          decoration: InputDecoration(
                            labelText: 'auth.password'.trans(),
                          ),
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          onFieldSubmitted: (_) => _submit(),
                          validator: widget.controller.rules(
                            'password',
                            'required',
                          ),
                        ),
                        const SizedBox(height: 24),
                        Obx(
                          () => FilledButton(
                            onPressed: widget.controller.loading.value
                                ? null
                                : _submit,
                            child: Text('auth.login'.trans()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
