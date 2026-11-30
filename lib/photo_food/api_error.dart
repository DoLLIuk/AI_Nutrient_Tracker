import '../measurement_units.dart';

class ApiError {
  final String code;
  final String message;
  final String? requestId;
  final String? clientTraceId;
  final int? statusCode;

  const ApiError({
    required this.code,
    required this.message,
    this.requestId,
    this.clientTraceId,
    this.statusCode,
  });

  /// Reference that support can use even when the request never reached API.
  String? get diagnosticId => clientTraceId ?? requestId;

  ApiError withTrace({String? requestId, String? clientTraceId}) {
    return ApiError(
      code: code,
      message: message,
      requestId: requestId ?? this.requestId,
      clientTraceId: clientTraceId ?? this.clientTraceId,
      statusCode: statusCode,
    );
  }

  factory ApiError.fromEnvelope(Map<String, dynamic> json, {int? statusCode}) {
    final envelope = json['error'];
    if (envelope is Map<String, dynamic>) {
      return ApiError(
        code: (envelope['code'] as String?) ?? 'INTERNAL_ERROR',
        message: (envelope['message'] as String?) ?? 'Internal server error',
        requestId: envelope['request_id'] as String?,
        statusCode: statusCode,
      );
    }
    return ApiError(
      code: 'INTERNAL_ERROR',
      message: 'Internal server error',
      statusCode: statusCode,
    );
  }
}

String mapErrorCodeToMessage(
  String code, {
  FoodWeightUnit foodWeightUnit = FoodWeightUnit.g,
}) {
  switch (code) {
    case 'PHOTO_PICK_FAILED':
      return 'Could not recover or open the photo. Check camera/photos access, then discard this draft and choose again.';
    case 'SCAN_STORAGE_FAILED':
      return 'Could not save the scan on this device. Free some storage and try again.';
    case 'SCAN_PENDING':
      return 'A saved scan needs attention. Check it or discard it before taking another photo.';
    case 'RECOVERY_NOT_SUPPORTED':
      return 'Photo scanning needs a service update. You can add your meal manually.';
    case 'OPERATION_PENDING':
      return 'Your scan is still processing. Check again shortly.';
    case 'OPERATION_UNCERTAIN':
      return 'This scan was interrupted. Check once more or discard it and start a new scan.';
    case 'OPERATION_STORE_UNAVAILABLE':
      return 'Your photo is saved on this device. Please check the scan again later.';
    case 'OPERATION_CONFLICT':
      return 'This saved scan could not be matched. Discard it before starting a new scan.';
    case 'UNAUTHORIZED':
      return 'Invalid API key.';
    case 'NO_FOOD_DETECTED':
      return 'No food detected in the photo.';
    case 'IMAGE_UNCLEAR':
      return 'Image is blurry. Please try another photo.';
    case 'UNSUPPORTED_IMAGE_TYPE':
      return 'Unsupported format. Use JPG, PNG, or WEBP.';
    case 'IMAGE_TOO_LARGE':
      return 'File is too large. Maximum size is 8MB.';
    case 'EMPTY_IMAGE_FILE':
      return 'Image file is empty.';
    case 'INVALID_IMAGE_FILE':
      return 'File is corrupted or not an image.';
    case 'IMAGE_FILE_REQUIRED':
      return 'Please select an image.';
    case 'PORTION_OUT_OF_RANGE':
      return foodWeightUnit.confirmationRangeMessage;
    case 'RATE_LIMITED':
      return 'Too many requests. Please try again later.';
    case 'REQUEST_TIMEOUT':
      return 'Analysis is taking too long. Please try again.';
    case 'PROVIDER_TIMEOUT':
      return 'Analysis took too long. Please try again.';
    case 'PROVIDER_REQUEST_FAILED':
    case 'PROVIDER_ERROR':
    case 'MODEL_OUTPUT_INVALID':
      return 'Analysis is temporarily unavailable. Please try again.';
    case 'REQUEST_NOT_FOUND':
      return 'Request not found. Please upload the photo again.';
    case 'ESTIMATED_PORTION_UNAVAILABLE':
      return 'AI estimate is unavailable. Enter the weight in ${foodWeightUnit.name}.';
    case 'NETWORK_ERROR':
      return 'Network issue. Check your connection.';
    case 'CONNECTION_ERROR':
      return 'Cannot reach the analysis service. Check the connection and try again.';
    case 'SECURE_CONNECTION_ERROR':
      return 'Secure connection failed. Please try again later.';
    case 'INVALID_SERVER_RESPONSE':
      return 'Analysis service returned an invalid response. Please try again.';
    case 'INTERNAL_ERROR':
      return 'Something went wrong while processing the photo. Please try again.';
    default:
      return 'Could not process request. Please try again.';
  }
}

class ApiException implements Exception {
  final ApiError error;

  const ApiException(this.error);

  @override
  String toString() => 'ApiException(${error.code})';
}
