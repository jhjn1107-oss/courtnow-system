import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The API is the authority; demo mode never truncates stored court arrays.
class CourtDemo {
  static Map<String, dynamic> offlineGym(Map<String, dynamic> gym) {
    final copy = Map<String, dynamic>.from(gym);
    copy['apiConnected'] = false;
    copy['courtObservation'] = {
      for (var i=0; i<(gym['courtCount'] as int? ?? 0); i++)
        '$i': {'status':'unknown', 'reason':'api_unreachable', 'personCount':null,
          'insidePersonCount':null, 'totalPersonCount':null, 'occupancy':null},
    };
    return copy;
  }
  static bool enabled(Map<String, dynamic> gym) => gym['demoMode'] == true;

  static Map<String, dynamic> observations(Map<String, dynamic> gym) {
    final result = Map<String, dynamic>.from(gym['courtObservation'] as Map? ?? {});
    final first = result['0'] as Map?;
    if (enabled(gym) && first?['status'] != 'active') {
      result['0'] = {...?first, 'status': 'unknown', 'personCount': null};
    }
    return result;
  }

  static List<int> indices(Map<String, dynamic> gym) {
    final count = gym['courtCount'] as int? ?? 0;
    return List<int>.generate(enabled(gym) && count > 0 ? 1 : count, (i) => i);
  }

  static bool includesQueue(
    Map<String, dynamic> gym,
    Map<String, dynamic> item,
  ) {
    if (!enabled(gym)) return true;
    final index = item['courtIndex'] as int? ?? -1;
    return index == 0 || index == -1;
  }

  static String aiLabel(Map? observation, int status) {
    if (observation?['status'] != 'active') {
      return switch (status) {
        0 => '사용 가능',
        1 => '예약됨',
        2 => '사용 중',
        _ => '연결 대기',
      };
    }
    return switch (observation?['occupancy']) {
      'playing' => '경기 시작',
      'occupied' => '사용 중',
      'empty' => status == 1 ? '예약됨' : '사용 가능',
      _ => status == 2 ? '사용 중' : (status == 1 ? '예약됨' : '사용 가능'),
    };
  }

  static String countsLabel(Map? observation) {
    final total = observation?['totalPersonCount'];
    final inside = observation?['status'] == 'active'
        ? (observation?['insidePersonCount'] ?? observation?['personCount']) : null;
    return '전체 감지 인원: ${total is int && total >= 0 ? total : 0}명\n'
        '코트 내부 인원: ${inside is int && inside >= 0 ? inside : 0}명';
  }

  static int? personCount(Map<String, dynamic>? observation) {
    if (observation?['reason'] == 'feet_occluded' || observation?['reason'] == 'feet_recovering') return null;
    final count = observation?['personCount'];
    return observation?['status'] == 'active' && count is int && count >= 0
        ? count
        : null;
  }
}

class CourtApiException implements Exception {
  final int statusCode;
  final String message;
  const CourtApiException(this.statusCode, this.message);
  @override
  String toString() => 'CourtApiException($statusCode): $message';
}

class Timestamp {
  final DateTime value;
  Timestamp._(this.value);
  factory Timestamp.now() => Timestamp._(DateTime.now().toUtc());
  String toJson() => value.toIso8601String();
}

class FieldValue {
  final Map<String, dynamic> value;
  const FieldValue._(this.value);
  factory FieldValue.serverTimestamp() =>
      const FieldValue._({'__op': 'server_timestamp'});
  factory FieldValue.arrayUnion(List<dynamic> values) =>
      FieldValue._({'__op': 'array_union', 'values': values});
  factory FieldValue.arrayRemove(List<dynamic> values) =>
      FieldValue._({'__op': 'array_remove', 'values': values});
}

dynamic _jsonValue(dynamic value) {
  if (value is Timestamp) return value.toJson();
  if (value is FieldValue) return value.value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), _jsonValue(item)));
  }
  if (value is Iterable) return value.map(_jsonValue).toList();
  return value;
}

class CourtApi {
  CourtApi._();
  static final CourtApi instance = CourtApi._();

  static const String baseUrl = String.fromEnvironment(
    'COURTNOW_API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );
  String? _adminToken;

  bool get isAdmin => _adminToken != null;

  Future<bool> authenticateAdmin(String password) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/admin/login'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'password': password}),
          )
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return false;
      _adminToken =
          (jsonDecode(response.body) as Map<String, dynamic>)['token']
              as String?;
      return _adminToken != null;
    } catch (_) {
      return false;
    }
  }

  void signOutAdmin() => _adminToken = null;

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_adminToken != null) 'Authorization': 'Bearer $_adminToken',
  };

  Future<dynamic> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: query?.map(
        (key, value) => MapEntry(key, value.toString()),
      ),
    );
    late http.Response response;
    switch (method) {
      case 'GET':
        response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 4));
        break;
      case 'POST':
        response = await http.post(
          uri,
          headers: _headers,
          body: jsonEncode(_jsonValue(body)),
        );
        break;
      case 'PATCH':
        response = await http.patch(
          uri,
          headers: _headers,
          body: jsonEncode(_jsonValue(body)),
        );
        break;
      case 'DELETE':
        response = await http.delete(uri, headers: _headers);
        break;
      default:
        throw ArgumentError('Unsupported method: $method');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CourtApiException(response.statusCode, response.body);
    }
    return response.body.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
  }
}

class CourtDatabase {
  CourtDatabase._();
  static final CourtDatabase instance = CourtDatabase._();
  CollectionReference collection(String name) => CollectionReference(name);
}

class Query {
  final String collectionName;
  final String? parentId;
  final String? filterField;
  final dynamic filterValue;
  final String? orderField;
  final int? resultLimit;

  const Query(
    this.collectionName, {
    this.parentId,
    this.filterField,
    this.filterValue,
    this.orderField,
    this.resultLimit,
  });

  Query where(String field, {required dynamic isEqualTo}) => Query(
    collectionName,
    parentId: parentId,
    filterField: field,
    filterValue: isEqualTo,
    orderField: orderField,
    resultLimit: resultLimit,
  );

  Query orderBy(String field) => Query(
    collectionName,
    parentId: parentId,
    filterField: filterField,
    filterValue: filterValue,
    orderField: field,
    resultLimit: resultLimit,
  );

  Query limit(int value) => Query(
    collectionName,
    parentId: parentId,
    filterField: filterField,
    filterValue: filterValue,
    orderField: orderField,
    resultLimit: value,
  );

  String get _path {
    if (collectionName == 'gyms') return '/api/gyms';
    if (collectionName == 'queue' && parentId != null) {
      return '/api/gyms/$parentId/queue';
    }
    throw UnsupportedError('Unsupported collection: $collectionName');
  }

  Future<QuerySnapshot> get() async {
    final raw = await CourtApi.instance.request(
      'GET',
      _path,
      query: {
        if (filterField != null) 'field': filterField,
        if (filterField != null) 'equals': jsonEncode(_jsonValue(filterValue)),
        if (orderField != null) 'order_by': orderField,
        if (resultLimit != null) 'limit': resultLimit,
      },
    ) as List<dynamic>;
    final docs = raw
        .map(
          (item) => QueryDocumentSnapshot._(
            (item as Map<String, dynamic>)['id'].toString(),
            Map<String, dynamic>.from(item['data'] as Map),
            DocumentReference(
              collectionName,
              item['id'].toString(),
              parentId: parentId,
            ),
          ),
        )
        .toList();
    return QuerySnapshot(docs);
  }

  Stream<QuerySnapshot> snapshots() async* {
    QuerySnapshot? last;
    while (true) {
      try {
        last = await get();
        yield last;
      } catch (_) {
        if (collectionName == 'gyms' && last != null) {
          yield QuerySnapshot(last.docs.map((doc) => QueryDocumentSnapshot._(
            doc.id, CourtDemo.offlineGym(doc.data()), doc.reference)).toList());
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
  }
}

class CollectionReference extends Query {
  const CollectionReference(super.collectionName, {super.parentId});

  DocumentReference doc([String? id]) => DocumentReference(
    collectionName,
    id ?? DateTime.now().microsecondsSinceEpoch.toString(),
    parentId: parentId,
  );

  Future<DocumentReference> add(Map<String, dynamic> data) async {
    final raw = await CourtApi.instance.request(
      'POST',
      _path,
      body: {'data': data},
    ) as Map<String, dynamic>;
    return DocumentReference(
      collectionName,
      raw['id'].toString(),
      parentId: parentId,
    );
  }
}

class DocumentReference {
  final String collectionName;
  final String id;
  final String? parentId;
  const DocumentReference(this.collectionName, this.id, {this.parentId});

  String get _path {
    if (collectionName == 'gyms') return '/api/gyms/$id';
    if (collectionName == 'queue' && parentId != null) {
      return '/api/gyms/$parentId/queue/$id';
    }
    throw UnsupportedError('Unsupported document: $collectionName/$id');
  }

  CollectionReference collection(String name) {
    if (collectionName != 'gyms' || name != 'queue') {
      throw UnsupportedError('Only gyms/{id}/queue is supported');
    }
    return CollectionReference('queue', parentId: id);
  }

  Future<DocumentSnapshot> get() async {
    try {
      final raw =
          await CourtApi.instance.request('GET', _path) as Map<String, dynamic>;
      return DocumentSnapshot._(
        id,
        Map<String, dynamic>.from(raw['data'] as Map),
        this,
        true,
      );
    } on CourtApiException catch (error) {
      if (error.statusCode == 404)
        return DocumentSnapshot._(id, null, this, false);
      rethrow;
    }
  }

  Stream<DocumentSnapshot> snapshots() async* {
    DocumentSnapshot? last;
    while (true) {
      try {
        last = await get();
        yield last;
      } catch (_) {
        if (collectionName == 'gyms' && last?.data() != null) {
          yield DocumentSnapshot._(id, CourtDemo.offlineGym(last!.data()!), this, true);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
  }

  Future<void> set(Map<String, dynamic> data) async {
    await update(data);
  }

  Future<void> update(Map<String, dynamic> data) async {
    await CourtApi.instance.request('PATCH', _path, body: {'data': data});
  }

  Future<void> delete() async {
    await CourtApi.instance.request('DELETE', _path);
  }
}

class DocumentSnapshot {
  final String id;
  final Map<String, dynamic>? _data;
  final DocumentReference reference;
  final bool exists;
  const DocumentSnapshot._(this.id, this._data, this.reference, this.exists);
  Map<String, dynamic>? data() => _data;
  dynamic operator [](String key) => _data?[key];
}

class QueryDocumentSnapshot extends DocumentSnapshot {
  const QueryDocumentSnapshot._(
    String id,
    Map<String, dynamic> data,
    DocumentReference reference,
  ) : super._(id, data, reference, true);

  @override
  Map<String, dynamic> data() => super.data()!;
}

class QuerySnapshot {
  final List<QueryDocumentSnapshot> docs;
  const QuerySnapshot(this.docs);
}
