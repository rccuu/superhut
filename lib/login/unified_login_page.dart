import 'dart:async';

import 'package:flutter/material.dart';
import 'package:superhut/core/services/app_logger.dart';
import 'package:superhut/home/home_route.dart';
import 'package:superhut/login/hut/sms_command.dart';
import 'package:superhut/login/hut_cas_login_page.dart';
import 'package:superhut/login/hut_sms_login_enabled.dart';
import 'package:superhut/login/webview_login_screen.dart';
import 'package:superhut/utils/course/coursemain.dart';
import 'package:superhut/utils/hut_user_api.dart';

import '../core/services/app_auth_storage.dart';
import '../core/ui/app_loading_indicator.dart';
import '../core/ui/app_page_route.dart';
import '../core/ui/app_snack_bar.dart';
import '../core/ui/apple_glass.dart';
import '../core/ui/color_scheme_ext.dart';

typedef UnifiedLoginHomeRouteBuilder = Route<void> Function({int initialIndex});
typedef UnifiedLoginAuthenticator =
    Future<bool> Function({required String username, required String password});
typedef UnifiedLoginJwxtCredentialLoader =
    Future<Map<String, String>?> Function(BuildContext context);
typedef UnifiedLoginSavedCredentialLoader =
    Future<({String username, String password})> Function();
typedef UnifiedLoginOfficialLoginOpener =
    Future<bool?> Function(
      BuildContext context, {
      required String username,
      required String password,
    });
typedef UnifiedLoginDetailedAuthenticator =
    Future<HutAuthResult> Function({
      required String username,
      required String password,
    });

enum _UnifiedLoginMode { password, sms }

enum _SmsStep { phone, code }

const _UnifiedLoginMode _smsModeDefault =
    kHutSmsLoginEnabled ? _UnifiedLoginMode.sms : _UnifiedLoginMode.password;

class UnifiedLoginPage extends StatefulWidget {
  const UnifiedLoginPage({
    super.key,
    this.buildHomeRoute,
    this.loginWithHut,
    this.loginWithHutDetailed,
    this.loadJwxtCredentials,
    this.loadSavedLoginCredentials,
    this.openOfficialLogin,
    this.smsCommand,
    this.returnToCaller = false,
  });

  final UnifiedLoginHomeRouteBuilder? buildHomeRoute;
  final UnifiedLoginAuthenticator? loginWithHut;
  final UnifiedLoginDetailedAuthenticator? loginWithHutDetailed;
  final UnifiedLoginJwxtCredentialLoader? loadJwxtCredentials;
  final UnifiedLoginSavedCredentialLoader? loadSavedLoginCredentials;
  final UnifiedLoginOfficialLoginOpener? openOfficialLogin;
  final HutSmsLoginCommand? smsCommand;

  /// 是否由调用方 push 进入（webview / 功能页）：成功后 pop(true) 返回调用方续会话。
  final bool returnToCaller;

  static Route<bool?> route() {
    return buildAppPageRoute<bool?>(
      builder: (context) => const UnifiedLoginPage(),
      androidTransitionDuration: const Duration(milliseconds: 130),
      androidReverseTransitionDuration: const Duration(milliseconds: 110),
    );
  }

  @override
  State<UnifiedLoginPage> createState() => _UnifiedLoginPageState();
}

class _UnifiedLoginPageState extends State<UnifiedLoginPage> {
  final TextEditingController _userNoController = TextEditingController();
  final TextEditingController _pwdController = TextEditingController();
  final TextEditingController _mobileController = TextEditingController();
  final TextEditingController _smsCodeController = TextEditingController();
  final ValueNotifier<bool> _isLoadingNotifier = ValueNotifier<bool>(false);

  late final HutSmsLoginCommand _smsCommand;
  _UnifiedLoginMode _mode = _smsModeDefault;
  _SmsStep _smsStep = _SmsStep.phone;
  final FocusNode _smsCodeFocusNode = FocusNode();
  final GlobalKey _smsCodeFieldKey = GlobalKey();
  String? _inlineText;
  AppSnackBarType? _inlineType;
  bool _mobilePrefillDone = false;
  bool _isOpeningOfficialLogin = false;
  bool _isContinuingAsGuest = false;

  bool get _isLoading => _isLoadingNotifier.value;

  bool get _smsModeEnabled => kHutSmsLoginEnabled;

  @override
  void initState() {
    super.initState();
    _smsCommand = widget.smsCommand ?? HutSmsLoginCommand();
    _smsCommand.onCountdownChanged = () {
      if (mounted) {
        setState(() {});
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSavedCredentials();
      unawaited(_prefillMobile());
    });
  }

  Future<void> _prefillMobile() async {
    final mobile = await AppAuthStorage.instance.readHutMobile();
    if (!mounted || mobile.isEmpty || _mobilePrefillDone) {
      return;
    }
    if (_mobileController.text.isEmpty) {
      _mobileController.text = mobile;
    }
    _mobilePrefillDone = true;
  }

  @override
  void dispose() {
    _userNoController.dispose();
    _pwdController.dispose();
    _mobileController.dispose();
    _smsCodeController.dispose();
    _smsCodeFocusNode.dispose();
    _isLoadingNotifier.dispose();
    _smsCommand.onCountdownChanged = null;
    _smsCommand.dispose();
    super.dispose();
  }

  Future<void> _loadSavedCredentials() async {
    final initialUsername = _userNoController.text;
    final initialPassword = _pwdController.text;
    final ({String username, String password}) savedCredentials;
    try {
      savedCredentials = await _readSavedLoginCredentials();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Failed to load saved unified login credentials',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('读取已保存账号失败，请手动输入', type: AppSnackBarType.warning);
      return;
    }
    if (!mounted) {
      return;
    }

    if (_userNoController.text == initialUsername &&
        savedCredentials.username.isNotEmpty) {
      _userNoController.text = savedCredentials.username;
    }
    if (_pwdController.text == initialPassword &&
        savedCredentials.password.isNotEmpty) {
      _pwdController.text = savedCredentials.password;
    }
  }

  Future<({String username, String password})>
  _readSavedLoginCredentials() async {
    final loader = widget.loadSavedLoginCredentials;
    if (loader != null) {
      return loader();
    }

    final storage = AppAuthStorage.instance;
    final savedUser = await storage.readJwxtUsername();
    final savedPassword = await storage.readJwxtPassword();
    return (username: savedUser, password: savedPassword);
  }

  void _showSnackBar(
    String message, {
    AppSnackBarType type = AppSnackBarType.info,
  }) {
    if (!mounted) {
      return;
    }

    showAppSnackBar(context, message: message, type: type);
  }

  String _maskMobile(String mobile) {
    final text = mobile.trim();
    if (text.length < 7) {
      return text;
    }
    return '${text.substring(0, 3)}****${text.substring(text.length - 4)}';
  }

  void _clearInlineFeedback() {
    if (_inlineText == null && _inlineType == null) {
      return;
    }
    _inlineText = null;
    _inlineType = null;
    if (mounted) {
      setState(() {});
    }
  }

  void _setInlineFeedback(String text, AppSnackBarType type) {
    if (!mounted) {
      return;
    }
    setState(() {
      _inlineText = text;
      _inlineType = type;
    });
  }

  void _changePhoneNumber() {
    _smsCommand.reset();
    _smsCodeController.clear();
    _clearInlineFeedback();
    setState(() => _smsStep = _SmsStep.phone);
  }

  void _focusSmsCode() {
    if (!mounted) {
      return;
    }
    _smsCodeFocusNode.requestFocus();
    final fieldContext = _smsCodeFieldKey.currentContext;
    if (fieldContext != null) {
      Scrollable.ensureVisible(
        fieldContext,
        duration: const Duration(milliseconds: 200),
        // 已在可视区内时无需滚动：显式对齐会让内容因 mode 链接溢出而触发无谓的滚动动画，
        // 动画期间 Scrollable 会忽略指针事件，导致验证码框出现后的短时间内无法点按。
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
  }

  void _setLoading(bool isLoading) {
    if (!mounted || _isLoading == isLoading) {
      return;
    }

    _isLoadingNotifier.value = isLoading;
  }

  void _finishLogin() {
    unawaited(ensureCourseScheduleFreshness());
    if (widget.returnToCaller) {
      Navigator.of(context).pop(true);
      return;
    }
    Navigator.of(
      context,
    ).pushAndRemoveUntil(_buildHomeRoute(initialIndex: 0), (route) => false);
  }

  Route<void> _buildHomeRoute({required int initialIndex}) {
    final builder = widget.buildHomeRoute ?? buildHomePageRoute;
    return builder(initialIndex: initialIndex);
  }

  Future<bool> _loginWithHut({
    required String username,
    required String password,
  }) {
    final login = widget.loginWithHut;
    if (login != null) {
      return login(username: username, password: password);
    }
    return HutUserApi().userLogin(username: username, password: password);
  }

  Future<HutAuthResult> _loginWithHutDetailed({
    required String username,
    required String password,
  }) {
    final detailed = widget.loginWithHutDetailed;
    if (detailed != null) {
      return detailed(username: username, password: password);
    }
    return HutUserApi().userLoginDetailed(
      username: username,
      password: password,
    );
  }

  Future<Map<String, String>?> _loadJwxtCredentials(BuildContext context) {
    final loader = widget.loadJwxtCredentials;
    if (loader != null) {
      return loader(context);
    }
    return HutCasTokenRetriever.getJwxtTokenAndCookie(context);
  }

  void _continueAsGuest() {
    if (_isContinuingAsGuest) {
      return;
    }

    _isContinuingAsGuest = true;
    try {
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop(false);
        return;
      }

      navigator.pushAndRemoveUntil(
        _buildHomeRoute(initialIndex: 1),
        (route) => false,
      );
    } catch (error, stackTrace) {
      AppLogger.error(
        'Failed to continue as guest',
        error: error,
        stackTrace: stackTrace,
      );
      _isContinuingAsGuest = false;
      _showSnackBar('无法进入游客模式，请稍后重试', type: AppSnackBarType.error);
    }
  }

  /// 切换登录方式时把账号同步过去。
  ///
  /// 密码登录的学号/手机号与验证码登录的手机号是同一个账号，用户在其中一处
  /// 输入后切到另一处不应重新输入。目标输入框已有内容时保留用户已输入的值，
  /// 不被覆盖；同步只改内存中的输入框，不写凭据存储也不触发请求。
  void _syncAccountAcrossModes(_UnifiedLoginMode previousMode) {
    if (previousMode == _mode) {
      return;
    }
    final TextEditingController source =
        previousMode == _UnifiedLoginMode.password
            ? _userNoController
            : _mobileController;
    final TextEditingController target =
        _mode == _UnifiedLoginMode.password
            ? _userNoController
            : _mobileController;
    if (target.text.isNotEmpty || source.text.isEmpty) {
      return;
    }
    target.text = source.text;
  }

  void _switchMode(_UnifiedLoginMode mode) {
    final previousMode = _mode;
    setState(() => _mode = mode);
    _syncAccountAcrossModes(previousMode);
  }

  Widget _buildModeSwitch() {
    if (!_smsModeEnabled) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<_UnifiedLoginMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: _UnifiedLoginMode.sms,
            label: Text('验证码登录'),
          ),
          ButtonSegment(
            value: _UnifiedLoginMode.password,
            label: Text('密码登录'),
          ),
        ],
        selected: {_mode},
        onSelectionChanged:
            _isLoading
                ? null
                : (selection) {
                  _clearInlineFeedback();
                  _switchMode(selection.first);
                },
      ),
    );
  }

  String get _primaryActionLabel {
    if (_mode == _UnifiedLoginMode.password) {
      return '登录并继续';
    }
    return _smsStep == _SmsStep.phone ? '获取验证码' : '登录并继续';
  }

  void _onPrimaryAction() {
    switch (_mode) {
      case _UnifiedLoginMode.password:
        unawaited(_loginWithCAS());
      case _UnifiedLoginMode.sms:
        if (_smsStep == _SmsStep.phone) {
          unawaited(_requestSmsCode());
        } else {
          unawaited(_loginWithSms());
        }
    }
  }

  Future<bool> _tryOfficialJwxtLogin(String reason) async {
    if (_isOpeningOfficialLogin) {
      return false;
    }

    _isOpeningOfficialLogin = true;
    try {
      _showSnackBar(reason, type: AppSnackBarType.warning);

      if (!mounted) {
        return false;
      }

      final opener = widget.openOfficialLogin ?? _openOfficialLoginPage;
      final username =
          _mode == _UnifiedLoginMode.sms
              ? _mobileController.text.trim()
              : _userNoController.text.trim();
      final password =
          _mode == _UnifiedLoginMode.sms ? '' : _pwdController.text;
      final result = await opener(
        context,
        username: username,
        password: password,
      );
      return result == true;
    } catch (error, stackTrace) {
      AppLogger.error(
        'Failed to open official JWXT login page',
        error: error,
        stackTrace: stackTrace,
      );
      _showSnackBar('无法打开教务系统官方登录页面，请稍后重试', type: AppSnackBarType.error);
      return false;
    } finally {
      _isOpeningOfficialLogin = false;
    }
  }

  Future<bool?> _openOfficialLoginPage(
    BuildContext context, {
    required String username,
    required String password,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder:
            (context) => WebViewLoginScreen(
              userNo: username,
              password: password,
              showText: '正在打开教务系统官方登录页面...',
              renew: false,
            ),
      ),
    );
  }

  Future<void> _completeAfterHutSuccess({
    required String username,
    required String password,
  }) async {
    if (!mounted) {
      return;
    }

    final result = await _loadJwxtCredentials(context);
    if (result == null || (result['token'] ?? '').isEmpty) {
      await _tryOfficialJwxtLogin('统一认证未返回教务凭据，正在切换到教务系统官方登录...');
      return;
    }

    await AppAuthStorage.instance.setFirstOpen(false);
    if (username.isNotEmpty && password.isNotEmpty) {
      await AppAuthStorage.instance.saveJwxtCredentials(
        username: username,
        password: password,
      );
    }

    if (!mounted) {
      return;
    }
    _finishLogin();
  }

  Future<void> _loginWithCAS() async {
    if (_isLoading) {
      return;
    }

    final username = _userNoController.text.trim();
    final password = _pwdController.text;

    if (username.isEmpty || password.isEmpty) {
      _showSnackBar('请输入学号/手机号和密码', type: AppSnackBarType.warning);
      return;
    }

    _setLoading(true);

    try {
      // Keep injected bool authenticator compatible; default path uses detailed.
      if (widget.loginWithHut != null) {
        final isLoginSuccess = await _loginWithHut(
          username: username,
          password: password,
        );
        if (!isLoginSuccess) {
          await _tryOfficialJwxtLogin('智慧工大登录失败，正在切换到教务系统官方登录...');
          return;
        }
      } else {
        final detailed = await _loginWithHutDetailed(
          username: username,
          password: password,
        );
        if (detailed.needMfa) {
          if (!mounted) {
            return;
          }
          _setInlineFeedback(
            detailed.message.isNotEmpty
                ? detailed.message
                : '需要二次验证，请使用验证码登录',
            AppSnackBarType.warning,
          );
          _switchMode(_UnifiedLoginMode.sms);
          return;
        }
        if (!detailed.success) {
          await _tryOfficialJwxtLogin('智慧工大登录失败，正在切换到教务系统官方登录...');
          return;
        }
      }

      await _completeAfterHutSuccess(username: username, password: password);
    } catch (error, stackTrace) {
      AppLogger.error(
        'Unified login failed unexpectedly',
        error: error,
        stackTrace: stackTrace,
      );
      await _tryOfficialJwxtLogin('登录过程异常，正在切换到教务系统官方登录...');
    } finally {
      _setLoading(false);
    }
  }

  Future<void> _requestSmsCode() async {
    if (_isLoading) {
      return;
    }
    final mobile = _mobileController.text.trim();
    if (mobile.isEmpty) {
      _setInlineFeedback('请输入手机号', AppSnackBarType.warning);
      return;
    }
    _setLoading(true);
    _clearInlineFeedback();
    try {
      final result = await _smsCommand.requestCode(mobile);
      if (!mounted) {
        return;
      }
      if (result.success) {
        setState(() => _smsStep = _SmsStep.code);
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusSmsCode());
      } else {
        _setInlineFeedback(
          result.message.isEmpty ? '获取验证码失败' : result.message,
          AppSnackBarType.error,
        );
      }
    } finally {
      _setLoading(false);
    }
  }

  Future<void> _loginWithSms() async {
    if (_isLoading) {
      return;
    }
    final mobile = _mobileController.text.trim();
    final code = _smsCodeController.text.trim();
    if (mobile.isEmpty || code.isEmpty) {
      _setInlineFeedback('请输入验证码', AppSnackBarType.warning);
      if (mobile.isEmpty) {
        setState(() => _smsStep = _SmsStep.phone);
      }
      return;
    }
    _setLoading(true);
    _clearInlineFeedback();
    try {
      final result = await _smsCommand.login(mobile: mobile, smscode: code);
      if (!mounted) {
        return;
      }
      if (!result.success) {
        _setInlineFeedback(
          result.message.isEmpty ? '登录失败' : result.message,
          AppSnackBarType.error,
        );
        return;
      }
      await _completeAfterHutSuccess(username: mobile, password: '');
    } catch (error, stackTrace) {
      AppLogger.error(
        'Unified SMS login failed unexpectedly',
        error: error,
        stackTrace: stackTrace,
      );
      await _tryOfficialJwxtLogin('登录过程异常，正在切换到教务系统官方登录...');
    } finally {
      _setLoading(false);
    }
  }

  Widget _buildPasswordFields() {
    return Column(
      children: [
        _LoginTextField(
          controller: _userNoController,
          keyboardType: TextInputType.number,
          maxLength: 13,
          hintText: '学号 / 手机号',
          prefixIcon: const Icon(Icons.person_outline_rounded),
        ),
        const SizedBox(height: 12),
        _LoginTextField(
          controller: _pwdController,
          maxLength: 40,
          hintText: '密码',
          prefixIcon: const Icon(Icons.lock_outline_rounded),
          obscureText: true,
        ),
      ],
    );
  }

  Widget _buildLoginFields() {
    if (_mode == _UnifiedLoginMode.password) {
      return Column(
        children: [_buildPasswordFields(), _buildInlineHint()],
      );
    }
    final hint = _buildInlineHint();
    if (_smsStep == _SmsStep.phone) {
      return Column(children: [_buildMobileField(), hint]);
    }
    return Column(children: [_buildSentRow(), _buildCodeField(), hint]);
  }

  Widget _buildMobileField() {
    return _LoginTextField(
      controller: _mobileController,
      keyboardType: TextInputType.phone,
      maxLength: 13,
      hintText: '手机号',
      prefixIcon: const Icon(Icons.phone_iphone_rounded),
      onChanged: (_) {
        _mobilePrefillDone = true;
      },
    );
  }

  Widget _buildCodeField() {
    final remaining = _smsCommand.remainingSeconds;
    final canRequest = remaining <= 0 && !_isLoading;
    // 右侧已有倒计时/「获取验证码」按钮，清除按钮嵌在它的左边，互不重叠。
    return _LoginTextField(
      key: _smsCodeFieldKey,
      controller: _smsCodeController,
      focusNode: _smsCodeFocusNode,
      keyboardType: TextInputType.number,
      maxLength: 8,
      hintText: '验证码',
      prefixIcon: const Icon(Icons.sms_outlined),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ClearButton(controller: _smsCodeController),
          TextButton(
            onPressed: canRequest ? () => unawaited(_requestSmsCode()) : null,
            child: Text(remaining > 0 ? '${remaining}s' : '获取验证码'),
          ),
        ],
      ),
    );
  }

  Widget _buildSentRow() {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            Icons.check_circle_rounded,
            size: 16,
            color: colorScheme.success,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '已发送到 ${_maskMobile(_mobileController.text)}',
              style: TextStyle(
                color: colorScheme.success,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            onPressed: _isLoading ? null : _changePhoneNumber,
            child: const Text('更换号码'),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineHint() {
    final text = _inlineText;
    final type = _inlineType;
    if (text == null || text.isEmpty || type == null) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    final color = switch (type) {
      AppSnackBarType.success => colorScheme.success,
      AppSnackBarType.error => colorScheme.error,
      AppSnackBarType.warning => colorScheme.warning,
      AppSnackBarType.info => colorScheme.primary,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            switch (type) {
              AppSnackBarType.success => Icons.check_circle_rounded,
              AppSnackBarType.error => Icons.error_rounded,
              _ => Icons.info_rounded,
            },
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final useLiteLayout = AppGlassPerformanceScope.shouldUseLiteLayoutOf(
      context,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: AppGlassBackground(
        style: AppGlassBackgroundStyle.soft,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                24,
                20,
                MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '工大盒子',
                        style: theme.textTheme.headlineLarge?.copyWith(
                          letterSpacing: -1.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    GlassPanel(
                      style: GlassPanelStyle.hero,
                      blur: useLiteLayout ? 0 : 24,
                      useBackdropFilter: !useLiteLayout,
                      borderRadius: BorderRadius.circular(34),
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildModeSwitch(),
                          const SizedBox(height: 18),
                          _buildLoginFields(),
                          const SizedBox(height: 18),
                          ValueListenableBuilder<bool>(
                            valueListenable: _isLoadingNotifier,
                            builder: (context, isLoading, _) {
                              final primaryLabel = _primaryActionLabel;
                              return Column(
                                children: [
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton(
                                      onPressed:
                                          isLoading ? null : _onPrimaryAction,
                                      child:
                                          isLoading
                                              ? const AppLoadingIndicator(
                                                size: 20,
                                                color: Colors.white,
                                              )
                                              : Text(primaryLabel),
                                    ),
                                  ),
                                  if (!widget.returnToCaller) ...[
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      width: double.infinity,
                                      child: TextButton(
                                        onPressed:
                                            isLoading ? null : _continueAsGuest,
                                        child: Text(
                                          Navigator.of(context).canPop()
                                              ? '暂不登录'
                                              : '先逛功能',
                                          style: TextStyle(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 登录页输入框：统一样式 + 右侧清除按钮。
///
/// 清除按钮的显隐取决于当前输入内容，而账号回填、模式同步和清除都会在外部
/// 直接改 `controller.text`（不会触发 onChange），所以这里自己监听控制器，
/// 保证无论内容怎么变按钮都能同步显示/隐藏。
class _LoginTextField extends StatefulWidget {
  const _LoginTextField({
    super.key,
    required this.controller,
    this.hintText,
    this.keyboardType,
    this.maxLength,
    this.prefixIcon,
    this.suffixIcon,
    this.focusNode,
    this.obscureText = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final String? hintText;
  final TextInputType? keyboardType;
  final int? maxLength;
  final Icon? prefixIcon;
  final Widget? suffixIcon;
  final FocusNode? focusNode;
  final bool obscureText;
  final ValueChanged<String>? onChanged;

  @override
  State<_LoginTextField> createState() => _LoginTextFieldState();
}

class _LoginTextFieldState extends State<_LoginTextField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clearButton = _ClearButton(controller: widget.controller);
    // 调用方自带右侧控件（验证码的倒计时按钮）时，清除按钮排在它左边。
    final suffixIcon =
        widget.suffixIcon == null
            ? clearButton
            : Row(mainAxisSize: MainAxisSize.min, children: [
              clearButton,
              widget.suffixIcon!,
            ]);
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      keyboardType: widget.keyboardType,
      style: theme.textTheme.titleMedium,
      maxLength: widget.maxLength,
      obscureText: widget.obscureText,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        hintText: widget.hintText,
        counterText: '',
        prefixIcon: widget.prefixIcon,
        suffixIcon: suffixIcon,
      ),
    );
  }
}

/// 输入框清除按钮（叉号）：有内容才显示，点击清空该输入框。
///
/// 从主题取色（[onSurfaceVariant]，与登录页其余次要文字一致），深浅色都正常。
/// 清空只影响当前输入框内容，不清已保存凭据。
class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.text.isEmpty) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      icon: const Icon(Icons.close_rounded),
      color: colorScheme.onSurfaceVariant,
      splashRadius: 18,
      visualDensity: VisualDensity.compact,
      tooltip: '清除',
      onPressed: controller.clear,
    );
  }
}
