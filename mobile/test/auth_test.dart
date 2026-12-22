import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/models/auth_model.dart';
import 'package:mobile/data/services/otp_provider.dart';
import 'package:mobile/presentation/view_models/auth_view_model.dart';

class _FailingOtpDriver extends MockOtpDriver {
  @override
  Future<SendOtpResult> sendOtp(String phone, {String purpose = 'general'}) async =>
      const SendOtpResult(provider: 'mock', message: 'gateway down', sent: false);
}

class _RealGatewayOtpDriver extends MockOtpDriver {
  @override
  Future<SendOtpResult> sendOtp(String phone, {String purpose = 'general'}) async =>
      const SendOtpResult(provider: 'nishchit', message: 'sent');
}

void main() {
  group('Pluggable OtpProvider Tests', () {
    test('MockOtpDriver sends and validates bypass code 123456', () async {
      final driver = MockOtpDriver();
      expect(driver.name, 'mock');

      final sendRes = await driver.sendOtp('01711223344');
      expect(sendRes.provider, 'mock');
      expect(sendRes.sessionId, isNotNull);

      // Successful verification
      final verifyRes = await driver.verifyOtp(phone: '01711223344', code: '123456');
      expect(verifyRes.verified, isTrue);
      expect(verifyRes.verificationToken, isNotEmpty);

      // Failed verification
      final failRes = await driver.verifyOtp(phone: '01711223344', code: '999999');
      expect(failRes.verified, isFalse);
    });

    test('FirebaseOtpDriver formats and handles mock firebase tokens', () async {
      final driver = FirebaseOtpDriver(backendBaseUrl: 'http://localhost:8080/api/v1');
      expect(driver.name, 'firebase');

      final sendRes = await driver.sendOtp('+8801711223344');
      expect(sendRes.provider, 'firebase');
    });

    test('AuthViewModel manages mode, steps, and provider switching', () {
      final vm = AuthViewModel();
      expect(vm.step, 0);
      expect(vm.mode, AuthMode.login);

      // Switch to register mode
      vm.setMode(AuthMode.register);
      expect(vm.mode, AuthMode.register);
      expect(vm.step, 0);

      // Set OTP driver
      vm.setOtpProvider(MockOtpDriver());
      expect(vm.activeOtpProviderName, 'mock');
    });

    test('BackendSmsOtpDriver reports an unreachable server as not sent', () async {
      final driver = BackendSmsOtpDriver(backendBaseUrl: 'http://127.0.0.1:1/api/v1');
      expect((await driver.sendOtp('01711223344')).sent, isFalse);
    });

    test('sendOtp only moves to the OTP step when the code was sent', () async {
      final vm = AuthViewModel();

      vm.setOtpProvider(_FailingOtpDriver());
      expect(await vm.sendOtp('01711223344'), isFalse);
      expect(vm.step, 0);
      expect(vm.isLoading, isFalse);
      expect(vm.successMessage, isNull);
      expect(vm.errorMessage, contains('gateway down'));

      vm.setOtpProvider(MockOtpDriver());
      expect(await vm.sendOtp('01711223344'), isTrue);
      expect(vm.step, 1);
      expect(vm.errorMessage, isNull);
    });

    test('demo OTP is offered only when the backend uses the mock provider', () async {
      final vm = AuthViewModel();

      vm.setOtpProvider(MockOtpDriver());
      await vm.sendOtp('01711223344');
      expect(vm.detectedOtp, '123456');
      expect(await vm.verifyOtp(vm.detectedOtp!), isTrue);

      vm.setOtpProvider(_RealGatewayOtpDriver());
      await vm.sendOtp('01711223344');
      expect(vm.step, 1);
      expect(vm.detectedOtp, isNull);
    });
  });
}
