import 'package:flutter/foundation.dart';
import '../../core/constants/app_constants.dart';
import '../../data/models/auth_model.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/otp_provider.dart';
import 'app_mode_view_model.dart';

enum AuthMode { login, register }

class AuthViewModel extends ChangeNotifier {
  final AuthService _authService = AuthService();

  bool _isLoading = false;
  String? _errorMessage;
  String? _successMessage;

  AuthMode _mode = AuthMode.login;
  // Steps in register mode:
  // 0: Phone / Login, 1: OTP Code verification, 2: Role selection (Shopkeeper vs Customer),
  // 3: Store Onboarding (Shopkeeper), 4: Customer Onboarding (Customer)
  int _step = 0;
  UserType _selectedSignupRole = UserType.shopkeeper;

  String _phone = '';
  String _verificationToken = '';
  bool _isPhoneAlreadyRegistered = false;
  String? _registeredStoreName;
  String? _registeredUserName;
  String? _detectedOtp;

  // Getters
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String? get successMessage => _successMessage;
  AuthMode get mode => _mode;
  int get step => _step;
  UserType get selectedSignupRole => _selectedSignupRole;
  String get phone => _phone;
  bool get isAuthenticated => _authService.isAuthenticated;
  UserModel? get currentUser => _authService.currentUser;
  StoreModel? get currentStore => _authService.currentStore;
  String get activeOtpProviderName => _authService.otpProvider.name;
  bool get isPhoneAlreadyRegistered => _isPhoneAlreadyRegistered;
  String? get registeredStoreName => _registeredStoreName;
  String? get registeredUserName => _registeredUserName;
  String? get detectedOtp => _detectedOtp;

  bool get isMerchant =>
      isAuthenticated &&
      currentUser != null &&
      (currentUser!.role == 'merchant' ||
          currentUser!.role == 'shopkeeper' ||
          currentUser!.role == 'admin' ||
          currentUser!.role == 'owner' ||
          currentUser!.role == 'cashier');

  bool get isCustomer =>
      isAuthenticated &&
      currentUser != null &&
      currentUser!.role == 'customer';



  void setMode(AuthMode mode) {
    _mode = mode;
    _step = 0;
    _errorMessage = null;
    _successMessage = null;
    _isPhoneAlreadyRegistered = false;
    _registeredStoreName = null;
    _registeredUserName = null;
    _detectedOtp = null;
    notifyListeners();
  }

  void setStep(int step) {
    _step = step;
    _errorMessage = null;
    notifyListeners();
  }

  void selectSignupRole(UserType role) {
    _selectedSignupRole = role;
    if (role == UserType.shopkeeper) {
      _step = 3; // Move to Store Onboarding
    } else {
      _step = 4; // Move to Customer Onboarding
    }
    _errorMessage = null;
    notifyListeners();
  }

  void setOtpProvider(OtpProvider provider) {
    _authService.setOtpProvider(provider);
    notifyListeners();
  }

  void switchToLoginWithPhone(String phone) {
    _mode = AuthMode.login;
    _step = 0;
    _phone = phone.trim();
    _errorMessage = null;
    _isPhoneAlreadyRegistered = false;
    notifyListeners();
  }

  // Pre-check if phone is already registered
  Future<CheckPhoneResult> checkPhone(String inputPhone) async {
    final cleanPhone = inputPhone.trim();
    if (cleanPhone.isEmpty) {
      _isPhoneAlreadyRegistered = false;
      _registeredStoreName = null;
      _registeredUserName = null;
      notifyListeners();
      return const CheckPhoneResult(
        registered: false,
        phone: '',
        message: 'Phone is empty',
      );
    }

    try {
      final res = await _authService.checkPhone(cleanPhone);
      _isPhoneAlreadyRegistered = res.registered;
      _registeredStoreName = res.storeName;
      _registeredUserName = res.name;
      notifyListeners();
      return res;
    } catch (_) {
      return CheckPhoneResult(
        registered: false,
        phone: cleanPhone,
        message: 'Failed to check phone',
      );
    }
  }

  // 1. Send OTP for Registration or Verification
  Future<bool> sendOtp(String inputPhone) async {
    final cleanPhone = inputPhone.trim();
    if (cleanPhone.isEmpty) {
      _errorMessage = 'দয়া করে একটি বৈধ ফোন নম্বর লিখুন';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // If registering, check whether number is already registered BEFORE sending OTP
      if (_mode == AuthMode.register) {
        final check = await _authService.checkPhone(cleanPhone);
        if (check.registered) {
          _isLoading = false;
          _isPhoneAlreadyRegistered = true;
          _registeredStoreName = check.storeName;
          _registeredUserName = check.name;
          _phone = cleanPhone;
          final storeLabel = (check.storeName != null && check.storeName!.isNotEmpty)
              ? ' (${check.storeName})'
              : '';
          _errorMessage = 'এই নম্বরটি ইতিমধ্যে নিবন্ধিত রয়েছে$storeLabel। দয়া করে সরাসরি লগইন করুন।';
          notifyListeners();
          return false;
        }
      }

      final res = await _authService.sendOtp(
        cleanPhone,
        purpose: _mode == AuthMode.register ? 'register' : 'general',
      );

      if (res.isAlreadyRegistered) {
        _isLoading = false;
        _isPhoneAlreadyRegistered = true;
        _phone = cleanPhone;
        _errorMessage = res.message;
        notifyListeners();
        return false;
      }

      // Stay on the current step so the user can retry when no code was sent
      if (!res.sent) {
        _isLoading = false;
        _successMessage = null;
        _errorMessage = 'OTP পাঠানো সম্ভব হয়নি: ${res.message}';
        notifyListeners();
        return false;
      }

      _phone = cleanPhone;
      _isPhoneAlreadyRegistered = false;
      _isLoading = false;
      _step = 1; // Move to OTP verification view
      _successMessage = res.message;
      // In mock mode no SMS is sent, so offer the demo code. Real gateways report
      // their own provider name and never reach this.
      _detectedOtp = res.provider == 'mock' ? AppConstants.demoOtp : null;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'OTP পাঠানো সম্ভব হয়নি: $e';
      notifyListeners();
      return false;
    }
  }

  // 2. Verify OTP Code
  Future<bool> verifyOtp(String code) async {
    final cleanCode = code.trim();
    if (cleanCode.length < 4) {
      _errorMessage = 'দয়া করে সঠিক ভেরিফিকেশন কোড দিন';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await _authService.verifyOtp(phone: _phone, code: cleanCode);
      _isLoading = false;

      if (res.verified) {
        _verificationToken = res.verificationToken;
        _detectedOtp = null;
        if (_mode == AuthMode.register) {
          _step = 2; // Move to Role Selection (Shopkeeper vs Customer)
        }
        notifyListeners();
        return true;
      } else {
        _errorMessage = res.message;
        notifyListeners();
        return false;
      }
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'ভেরিফিকেশন ব্যর্থ হয়েছে: $e';
      notifyListeners();
      return false;
    }
  }

  // 3. Register Merchant
  Future<bool> registerMerchant({
    required String name,
    required String storeName,
    required String storeAddress,
    required String pin,
  }) async {
    if (name.trim().isEmpty || storeName.trim().isEmpty || pin.trim().length < 4) {
      _errorMessage = 'দয়া করে সব তথ্য এবং নূন্যতম ৪-সংখ্যার পিন দিন';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.registerMerchant(
        phone: _phone,
        name: name.trim(),
        storeName: storeName.trim(),
        storeAddress: storeAddress.trim(),
        pin: pin.trim(),
        verificationToken: _verificationToken,
      );
      _isLoading = false;
      _step = 0;
      notifyListeners();
      NotificationService().registerToken();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  // 3b. Register Customer
  Future<bool> registerCustomer({
    required String name,
    required String pin,
  }) async {
    if (name.trim().isEmpty || pin.trim().length < 4) {
      _errorMessage = 'দয়া করে আপনার নাম এবং নূন্যতম ৪-সংখ্যার পিন দিন';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.registerCustomer(
        phone: _phone,
        name: name.trim(),
        pin: pin.trim(),
        verificationToken: _verificationToken,
      );
      _isLoading = false;
      _step = 0;
      notifyListeners();
      NotificationService().registerToken();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  // 4. Login with Phone & PIN
  Future<bool> loginWithPin({
    required String phone,
    required String pin,
  }) async {
    final cleanPhone = phone.trim().replaceAll(' ', '').replaceAll('-', '');
    final cleanPin = pin.trim();

    if (cleanPhone.isEmpty || cleanPin.length < 4) {
      _errorMessage = 'সঠিক ফোন নম্বর এবং পিন কোড প্রদান করুন';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.loginWithPin(phone: cleanPhone, pin: cleanPin);
      _phone = cleanPhone;
      _isLoading = false;
      notifyListeners();
      NotificationService().registerToken();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  // 5. Logout
  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();
    await _authService.logout();
    _isLoading = false;
    _step = 0;
    _phone = '';
    _verificationToken = '';
    notifyListeners();
  }
}
