import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../models/course.dart';

enum CourseApiErrorType {
  missingApiKey,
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
  static const String defaultBaseUrl = 'https://api.golfcourseapi.com';

  final http.Client _client;
  final String? _injectedApiKey;
  final String _baseUrl;
  final Duration timeout;

  CourseApiService({
    http.Client? client,
    String? apiKey,
    String baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client(),
       _injectedApiKey = apiKey,
       _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl;

  String _resolveApiKey() {
    final envKey = dotenv.isInitialized
        ? dotenv.env['Scratch_Course_API_Key']
        : null;
    final key = (_injectedApiKey ?? envKey ?? '').trim();
    if (key.isEmpty) {
      throw const CourseApiException(
        'Course API key is missing. Add Scratch_Course_API_Key to your .env file or use Custom Course.',
        type: CourseApiErrorType.missingApiKey,
      );
    }
    return key;
  }

  Map<String, String> _buildHeaders() {
    final apiKey = _resolveApiKey();
    return {
      HttpHeaders.authorizationHeader: 'Key $apiKey',
      HttpHeaders.acceptHeader: 'application/json',
    };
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
        'Unable to reach GolfCourseAPI. Check your internet connection or use Custom Course.',
        type: CourseApiErrorType.network,
      );
    } on http.ClientException {
      throw const CourseApiException(
        'Network error while contacting GolfCourseAPI. Check your connection or use Custom Course.',
        type: CourseApiErrorType.network,
      );
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw CourseApiException(
        'GolfCourseAPI rejected the API key. Verify Scratch_Course_API_Key in .env.',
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
        'Daily course search limit reached. Try again later or enter a custom course.',
        type: CourseApiErrorType.rateLimited,
        statusCode: 429,
      );
    }
    if (response.statusCode != 200) {
      throw CourseApiException(
        'GolfCourseAPI error (HTTP ${response.statusCode}). Please try again later.',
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
        'Received an unexpected response from GolfCourseAPI.',
        type: CourseApiErrorType.invalidResponse,
      );
    }
  }

  /// Searches GolfCourseAPI for courses matching [query].
  Future<List<CourseSummary>> searchCourses(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final uri = Uri.parse(
      '$_baseUrl/v1/search',
    ).replace(queryParameters: {'search_query': trimmed});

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

  /// Fetches full tee box and hole-by-hole par/yardage data for a course [id].
  ///
  /// Accepts either a GolfCourseAPI v1.4+ alphanumeric string ID (e.g.
  /// `'7k2m9qb4'`) or a legacy numeric `int` ID.
  Future<Course> getCourseById(Object id) async {
    final courseId = id.toString().trim();
    if (courseId.isEmpty) {
      throw const CourseApiException(
        'Course ID cannot be empty.',
        type: CourseApiErrorType.invalidResponse,
      );
    }

    final uri = Uri.parse(
      '$_baseUrl/v1/courses/${Uri.encodeComponent(courseId)}',
    );
    final decoded = await _getJson(uri);
    final rawCourse = decoded['course'] is Map
        ? Map<String, dynamic>.from(decoded['course'] as Map)
        : decoded;

    try {
      return Course.fromJson(rawCourse);
    } on TypeError {
      throw const CourseApiException(
        'Received incomplete course details from GolfCourseAPI.',
        type: CourseApiErrorType.invalidResponse,
      );
    }
  }
}

final courseApiServiceProvider = Provider<CourseApiService>((ref) {
  return CourseApiService();
});
