import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../models/course.dart';

enum CourseApiErrorType {
  unauthorized,
  rateLimited,
  notFound,
  network,
  server,
  invalidResponse,
}

class CourseApiException implements Exception {
  final String message;
  final CourseApiErrorType type;
  final int? statusCode;

  const CourseApiException(this.message, {required this.type, this.statusCode});

  @override
  String toString() => 'CourseApiException($type): $message';
}

class CourseApiService {
  static const String defaultBaseUrl = 'https://api.opengolfapi.org';
  static const Duration defaultTimeout = Duration(seconds: 9);

  final http.Client _client;
  final String? _injectedApiKey;
  final String _baseUrl;
  final Duration timeout;

  CourseApiService({
    http.Client? client,
    String? apiKey,
    String baseUrl = defaultBaseUrl,
    this.timeout = defaultTimeout,
  }) : _client = client ?? http.Client(),
       _injectedApiKey = apiKey,
       _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl;

  String? _resolveApiKey() {
    final key = (_injectedApiKey ?? AppConfig.courseApiKey ?? '').trim();
    return key.isEmpty ? null : key;
  }

  Map<String, String> _buildHeaders() {
    // Use lowercase string keys matching HttpHeaders constants so requests
    // behave identically on Android, iOS, and Web without dart:io HttpHeaders.
    final headers = <String, String>{'accept': 'application/json'};
    final apiKey = _resolveApiKey();
    if (apiKey != null) {
      headers['authorization'] = 'Bearer $apiKey';
    }
    return headers;
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final headers = _buildHeaders();

    final http.Response response;
    try {
      response = await _client.get(uri, headers: headers).timeout(timeout);
    } on TimeoutException {
      throw const CourseApiException(
        'Course lookup timed out. Check your connection or enter a custom course.',
        type: CourseApiErrorType.network,
      );
    } on SocketException {
      throw const CourseApiException(
        'Unable to reach OpenGolfAPI. Check your internet connection or use Custom Course.',
        type: CourseApiErrorType.network,
      );
    } on http.ClientException {
      throw const CourseApiException(
        'Network error while contacting OpenGolfAPI. Check your connection or use Custom Course.',
        type: CourseApiErrorType.network,
      );
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw CourseApiException(
        'OpenGolfAPI rejected the API key. Verify Scratch_Course_API_Key in .env.',
        type: CourseApiErrorType.unauthorized,
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode == 404) {
      throw const CourseApiException(
        'Course not found.',
        type: CourseApiErrorType.notFound,
        statusCode: 404,
      );
    }
    if (response.statusCode == 429) {
      throw const CourseApiException(
        'Course search rate limit reached. Try again later or enter a custom course.',
        type: CourseApiErrorType.rateLimited,
        statusCode: 429,
      );
    }
    if (response.statusCode != 200) {
      throw CourseApiException(
        'OpenGolfAPI error (HTTP ${response.statusCode}). Please try again later.',
        type: CourseApiErrorType.server,
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected top-level JSON object.');
      }
      return decoded;
    } on FormatException {
      throw const CourseApiException(
        'Received an unexpected response from OpenGolfAPI.',
        type: CourseApiErrorType.invalidResponse,
      );
    }
  }

  /// Searches OpenGolfAPI for courses matching [query].
  Future<List<CourseSummary>> searchCourses(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final uri = Uri.parse(
      '$_baseUrl/api/v1/courses/search',
    ).replace(queryParameters: {'q': trimmed});

    final decoded = await _getJson(uri);
    final rawCourses = decoded['courses'];
    if (rawCourses is! List) {
      return const [];
    }

    return rawCourses
        .whereType<Map>()
        .map(
          (course) => CourseSummary.fromJson(Map<String, dynamic>.from(course)),
        )
        .toList();
  }

  /// Fetches full course detail including tees and hole-by-hole pars/yardages
  /// from OpenGolfAPI (`GET /api/v1/courses/{id}`).
  Future<Course> getCourseById(Object id) async {
    final courseId = id.toString().trim();
    if (courseId.isEmpty) {
      throw const CourseApiException(
        'Course ID cannot be empty.',
        type: CourseApiErrorType.invalidResponse,
      );
    }

    final uri = Uri.parse(
      '$_baseUrl/api/v1/courses/${Uri.encodeComponent(courseId)}',
    );
    final decoded = await _getJson(uri);
    final rawCourse = decoded['course'] is Map
        ? Map<String, dynamic>.from(decoded['course'] as Map)
        : decoded;

    try {
      return Course.fromJson(rawCourse);
    } on TypeError {
      throw const CourseApiException(
        'Received incomplete course details from OpenGolfAPI.',
        type: CourseApiErrorType.invalidResponse,
      );
    }
  }
}

final courseApiServiceProvider = Provider<CourseApiService>((ref) {
  return CourseApiService();
});
