import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:wallet_melt/src/security/biometric_service.dart';

void main() {
  BiometricAuthStatus statusFor(LocalAuthExceptionCode code) =>
      BiometricService.resultForException(code).status;

  test('no plugin failure ever counts as success', () {
    for (final code in LocalAuthExceptionCode.values) {
      expect(BiometricService.resultForException(code).isSuccess, isFalse,
          reason: code.name);
    }
  });

  test('cancels are reported as cancels, not failures', () {
    for (final code in [
      LocalAuthExceptionCode.userCanceled,
      LocalAuthExceptionCode.systemCanceled,
      LocalAuthExceptionCode.timeout,
      LocalAuthExceptionCode.userRequestedFallback,
    ]) {
      expect(statusFor(code), BiometricAuthStatus.canceled, reason: code.name);
    }
  });

  test('lockouts, enrolment and availability keep their own status', () {
    expect(statusFor(LocalAuthExceptionCode.temporaryLockout),
        BiometricAuthStatus.lockedOut);
    expect(statusFor(LocalAuthExceptionCode.biometricLockout),
        BiometricAuthStatus.permanentlyLockedOut);
    expect(statusFor(LocalAuthExceptionCode.noBiometricsEnrolled),
        BiometricAuthStatus.notEnrolled);
    expect(statusFor(LocalAuthExceptionCode.noBiometricHardware),
        BiometricAuthStatus.notAvailable);
    expect(statusFor(LocalAuthExceptionCode.unknownError),
        BiometricAuthStatus.failure);
  });
}
