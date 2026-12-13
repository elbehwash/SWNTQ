part of 'demo_backend.dart';

/// The point of sale and customer ordering, for the browser demo. Same API and rules as the backend's
/// com.swntq.pos package where a tester can see them: roles and manager approval, server pricing, kitchen tickets,
/// voids, split bills, cash and QR payments, gapless receipt numbers, refunds, sessions with X/Z reports, online
/// orders with an acceptance deadline, and an audit log.
const _notFound = Object();
const _ranks = ['KITCHEN', 'WAITER', 'CASHIER', 'MANAGER', 'OWNER'];

extension _Pos on DemoBackend {
  // ------------------------------------------------------------------ state

  Map<String, dynamic> _pos(Map<String, dynamic> s, String merchantId) {
    final all = (s['pos'] ??= <String, dynamic>{}) as Map<String, dynamic>;
    return (all[merchantId] ??= <String, dynamic>{
      'settings': <String, dynamic>{
        'pricesIncludeTax': true, 'taxBps': 1400, 'serviceBps': 0, 'discountApprovalBps': 1000, 'dayStartHour': 4,
        'onlineOrdering': false, 'acceptMinutes': 5, 'openingHours': <String, dynamic>{}, 'receiptHeader': null,
        'receiptFooter': null, 'taxRegistrationNo': null,
      },
      'staff': <dynamic>[], 'categories': <dynamic>[], 'products': <dynamic>[], 'floors': <dynamic>[], 'tables': <dynamic>[],
      'sessions': <dynamic>[], 'moves': <dynamic>[], 'orders': <String, dynamic>{}, 'tickets': <dynamic>[], 'counters': <String, dynamic>{},
      'audit': <dynamic>[],
    }) as Map<String, dynamic>;
  }

  List<Map<String, dynamic>> _list(Map<String, dynamic> p, String k) => (p[k] as List).cast<Map<String, dynamic>>();
  String _now() => DateTime.now().toUtc().toIso8601String();
  int _next(Map<String, dynamic> p, String name) {
    final c = p['counters'] as Map<String, dynamic>;
    c[name] = ((c[name] as int?) ?? 0) + 1;
    return c[name] as int;
  }

  void _audit(Map<String, dynamic> p, Map<String, dynamic>? staff, String action, String entity, String? id, [Map<String, dynamic>? data]) {
    final a = p['audit'] as List;
    a.add({
      'id': a.length + 1, 'staffName': staff?['name'] ?? 'System', 'action': action, 'entity': entity, 'entityId': id,
      'data': {...?data}..removeWhere((k, v) => v == null), 'at': _now(),
    });
    if (a.length > 500) a.removeRange(0, a.length - 500);
  }

  void _notice(Map<String, dynamic> s, String merchantId, String name, Map<String, dynamic> data) {
    s['seq'] = (s['seq'] as int) + 1;
    (s['events'] as List).add({'seq': s['seq'], 'merchantId': merchantId, 'name': name, 'data': data});
  }

  Map<String, dynamic> _staffView(Map<String, dynamic> st) => {
        'id': st['id'], 'merchantId': st['merchantId'], 'name': st['name'], 'role': st['role'], 'active': st['active'],
        'hasPin': (st['pin'] as String? ?? '').isNotEmpty,
      };

  // ------------------------------------------------------------------ routing

  Future<Object?> _posRoute(String method, String path, Map<String, String> q, Map<String, dynamic>? b, Map<String, dynamic> s,
      Map<String, dynamic> m, String? staffToken) async {
    final p = _pos(s, m['id'] as String);
    final staffList = _list(p, 'staff');
    if (staffList.where((x) => x['role'] == 'OWNER').isEmpty) {
      staffList.add({'id': _id(s, 'st'), 'merchantId': m['id'], 'name': 'Owner', 'role': 'OWNER', 'pin': '', 'active': true, 'wrong': 0});
    }
    Map<String, dynamic> actor;
    if (staffToken != null && staffToken.startsWith('staff.')) {
      final st = staffList.where((x) => x['id'] == staffToken.substring(6)).firstOrNull;
      if (st == null || st['active'] != true) throw _Err(401, 'staff_signed_out', 'Sign in with your PIN again');
      actor = st;
    } else {
      actor = staffList.firstWhere((x) => x['role'] == 'OWNER');
    }
    final r = await _posDispatch(method, path, q, b ?? {}, s, m, p, actor);
    if (!identical(r, _notFound)) _save(s);
    return identical(r, _notFound) ? throw _Err(404, 'not_found', 'Not found: $method $path') : r;
  }

  void _require(Map<String, dynamic> actor, String role) {
    if (_ranks.indexOf(actor['role'] as String) < _ranks.indexOf(role)) {
      throw _Err(403, 'role_required', 'Only a ${role.toLowerCase()} or above can do this');
    }
  }

  Map<String, dynamic> _approve(Map<String, dynamic> p, Map<String, dynamic> actor, String role, Map<String, dynamic>? approval, String what) {
    if (_ranks.indexOf(actor['role'] as String) >= _ranks.indexOf(role)) return actor;
    if (approval == null) throw _Err(403, 'approval_required', 'A manager must approve: $what');
    final st = _list(p, 'staff').where((x) => x['id'] == approval['staffId']).firstOrNull;
    if (st == null || _ranks.indexOf(st['role'] as String) < _ranks.indexOf(role)) throw _Err(403, 'approval_required', 'This person cannot approve it');
    _checkStaffPin(st, approval['pin'] as String? ?? '');
    _audit(p, actor, 'APPROVAL', 'staff', st['id'] as String, {'approver': st['name'], 'for': what});
    return st;
  }

  void _checkStaffPin(Map<String, dynamic> st, String pin) {
    final locked = st['lockedUntil'] as String?;
    if (locked != null && DateTime.parse(locked).isAfter(DateTime.now())) throw _Err(403, 'pin_locked', 'Too many wrong PINs. Try again in 15 minutes');
    if ((st['pin'] as String? ?? '').isNotEmpty && st['pin'] == pin) {
      st['wrong'] = 0;
      return;
    }
    st['wrong'] = ((st['wrong'] as int?) ?? 0) + 1;
    if ((st['wrong'] as int) >= 5) {
      st['wrong'] = 0;
      st['lockedUntil'] = DateTime.now().add(const Duration(minutes: 15)).toIso8601String();
    }
    throw _Err(403, 'wrong_pin', 'Wrong PIN');
  }

  void _validPin(String pin) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) throw _Err(400, 'weak_pin', 'The POS PIN is 4 to 6 digits');
    if (pin.split('').toSet().length == 1 || '0123456789'.contains(pin) || '9876543210'.contains(pin)) {
      throw _Err(400, 'weak_pin', 'Choose a PIN that is not repeated or sequential');
    }
  }

  Map<String, dynamic>? _openSession(Map<String, dynamic> p, Map<String, dynamic> actor) =>
      _list(p, 'sessions').where((x) => x['staffId'] == actor['id'] && x['status'] == 'OPEN').firstOrNull;

  Future<Object?> _posDispatch(String method, String path, Map<String, String> q, Map<String, dynamic> b, Map<String, dynamic> s,
      Map<String, dynamic> m, Map<String, dynamic> p, Map<String, dynamic> actor) async {
    final key = '$method $path';
    final settings = p['settings'] as Map<String, dynamic>;
    RegExpMatch? match(String re) => RegExp('^$re\$').firstMatch(path);

    switch (key) {
      case 'GET /v1/pos/me':
        return {'staff': _staffView(actor), 'merchant': {'id': m['id'], 'name': m['name'], 'category': m['category']}, 'settings': settings,
          'session': _sessionView(p, _openSession(p, actor))};
      case 'GET /v1/pos/staff':
        return [for (final st in _list(p, 'staff')) _staffView(st)];
      case 'POST /v1/pos/staff':
        _require(actor, 'MANAGER');
        final role = b['role'] as String? ?? 'CASHIER';
        if (_ranks.indexOf(role) >= 3 && actor['role'] != 'OWNER') throw _Err(403, 'role_required', 'Only the owner can add managers');
        final name = (b['name'] as String? ?? '').trim();
        if (name.isEmpty) throw _Err(400, 'invalid_name', 'Enter a name');
        _validPin(b['pin'] as String? ?? '');
        final st = {'id': _id(s, 'st'), 'merchantId': m['id'], 'name': name, 'role': role, 'pin': b['pin'], 'active': true, 'wrong': 0};
        _list(p, 'staff').add(st);
        _audit(p, actor, 'STAFF_ADDED', 'staff', st['id'] as String, {'name': name, 'role': role});
        return _staffView(st);
      case 'POST /v1/pos/staff/unlock':
        final st = _list(p, 'staff').where((x) => x['id'] == b['staffId'] && x['active'] == true).firstOrNull;
        if (st == null) throw _Err(404, 'not_found', 'Staff member not found');
        if ((st['pin'] as String? ?? '').isEmpty) throw _Err(403, 'pin_not_set', 'Set a POS PIN for ${st['name']} first');
        try {
          _checkStaffPin(st, b['pin'] as String? ?? '');
        } on _Err {
          _save(s);
          rethrow;
        }
        _audit(p, st, 'STAFF_SIGNED_IN', 'staff', st['id'] as String);
        return {'token': 'staff.${st['id']}', 'staff': _staffView(st)};
      case 'GET /v1/pos/settings':
        return settings;
      case 'PUT /v1/pos/settings':
        _require(actor, 'MANAGER');
        for (final k in settings.keys.toList()) {
          if (b.containsKey(k)) settings[k] = b[k];
        }
        _audit(p, actor, 'SETTINGS_CHANGED', 'settings', null, {'onlineOrdering': settings['onlineOrdering'], 'taxBps': settings['taxBps']});
        return settings;
      case 'GET /v1/pos/menu':
        return _menu(p, archived: q['archived'] == 'true');
      case 'POST /v1/pos/menu/sample':
        _require(actor, 'MANAGER');
        if (_list(p, 'products').isNotEmpty) throw _Err(400, 'menu_not_empty', 'The sample menu can only be loaded into an empty menu');
        _sample(s, p, actor);
        return _menu(p);
      case 'POST /v1/pos/categories':
        _require(actor, 'MANAGER');
        final c = {'id': _id(s, 'c'), 'name': b['name'], 'color': b['color'], 'sort': b['sort'] ?? 0, 'active': b['active'] ?? true};
        _list(p, 'categories').add(c);
        _audit(p, actor, 'CATEGORY_ADDED', 'category', c['id'] as String, {'name': b['name']});
        return c;
      case 'POST /v1/pos/products':
        _require(actor, 'MANAGER');
        return _saveProduct(s, p, actor, null, b);
      case 'GET /v1/pos/floors':
        return _floors(p);
      case 'POST /v1/pos/floors':
        _require(actor, 'MANAGER');
        final f = {'id': _id(s, 'f'), 'name': b['name'], 'sort': b['sort'] ?? 0, 'active': true};
        _list(p, 'floors').add(f);
        _audit(p, actor, 'FLOOR_ADDED', 'floor', f['id'] as String, {'name': b['name']});
        return {...f, 'tables': []};
      case 'POST /v1/pos/tables':
        _require(actor, 'MANAGER');
        final t = {
          'id': _id(s, 't'), 'floorId': b['floorId'], 'name': b['name'], 'seats': b['seats'] ?? 4, 'shape': b['shape'] ?? 'SQUARE',
          'x': b['x'] ?? 0, 'y': b['y'] ?? 0, 'qr': 'swntq://table/${_id(s, 'Q').toUpperCase()}', 'active': true,
        };
        _list(p, 'tables').add(t);
        _audit(p, actor, 'TABLE_ADDED', 'table', t['id'] as String, {'name': b['name']});
        return t;
      case 'GET /v1/pos/sessions/current':
        return {'session': _sessionView(p, _openSession(p, actor))};
      case 'GET /v1/pos/sessions':
        _require(actor, 'MANAGER');
        return [for (final x in _list(p, 'sessions').reversed) _sessionView(p, x)];
      case 'POST /v1/pos/sessions':
        _require(actor, 'CASHIER');
        final open = _openSession(p, actor);
        if (open != null) return _sessionView(p, open);
        final x = {
          'id': _id(s, 'ss'), 'number': _next(p, 'SESSION'), 'staffId': actor['id'], 'staffName': actor['name'],
          'businessDate': _businessDate(settings), 'status': 'OPEN', 'openingCash': b['openingCash'] as int? ?? 0, 'openedAt': _now(),
        };
        _list(p, 'sessions').add(x);
        _audit(p, actor, 'SESSION_OPENED', 'session', x['id'] as String, {'number': x['number'], 'openingCash': x['openingCash']});
        return _sessionView(p, x);
      case 'GET /v1/pos/orders':
        final statuses = q['status']?.split(',');
        final date = q['date'];
        return (p['orders'] as Map).values
            .cast<Map<String, dynamic>>()
            .where((o) => statuses == null || statuses.contains(o['status']))
            .where((o) => date == null || (o['businessDate'] ?? (o['createdAt'] as String).substring(0, 10)) == date)
            .toList()
            .reversed
            .take(int.tryParse(q['limit'] ?? '') ?? 100)
            .map((o) => _orderView(s, p, o))
            .toList();
      case 'GET /v1/pos/kitchen':
        return _kitchen(p, q['station']);
      case 'GET /v1/pos/audit':
        _require(actor, 'MANAGER');
        return (p['audit'] as List).reversed.take(int.tryParse(q['limit'] ?? '') ?? 100).toList();
      case 'GET /v1/pos/audit/verify':
        return {'rows': (p['audit'] as List).length, 'intact': true, 'brokenAt': null};
      case 'GET /v1/pos/reports/sales':
        _require(actor, 'MANAGER');
        return _sales(p, q['from']!, q['to']!);
    }

    if (match(r'/v1/pos/staff/([^/]+)') case final mm? when method == 'PUT') {
      final st = _list(p, 'staff').where((x) => x['id'] == mm.group(1)).firstOrNull ?? (throw _Err(404, 'not_found', 'Staff member not found'));
      if (st['id'] != actor['id']) _require(actor, 'MANAGER');
      if (st['role'] == 'OWNER' && (b['active'] == false || (b['role'] != null && b['role'] != 'OWNER'))) {
        throw _Err(409, 'owner_required', 'The owner cannot be removed or demoted');
      }
      if (b['pin'] != null) _validPin(b['pin'] as String);
      for (final k in ['name', 'role', 'active', 'pin']) {
        if (b[k] != null) st[k] = b[k];
      }
      if (b['pin'] != null) st['wrong'] = 0;
      _audit(p, actor, 'STAFF_CHANGED', 'staff', st['id'] as String, {'name': b['name'], 'role': b['role'], 'active': b['active'], 'pinChanged': b['pin'] != null});
      return _staffView(st);
    }
    if (match(r'/v1/pos/categories/([^/]+)') case final mm? when method == 'PUT') {
      _require(actor, 'MANAGER');
      final c = _list(p, 'categories').firstWhere((x) => x['id'] == mm.group(1), orElse: () => throw _Err(404, 'not_found', 'Category not found'));
      for (final k in ['name', 'color', 'sort', 'active']) {
        if (b.containsKey(k)) c[k] = b[k];
      }
      return c;
    }
    if (match(r'/v1/pos/products/([^/]+)') case final mm? when method == 'PUT') {
      _require(actor, 'MANAGER');
      return _saveProduct(s, p, actor, mm.group(1), b);
    }
    if (match(r'/v1/pos/products/([^/]+)/availability') case final mm?) {
      _require(actor, 'CASHIER');
      final pr = _list(p, 'products').firstWhere((x) => x['id'] == mm.group(1), orElse: () => throw _Err(404, 'not_found', 'Product not found'));
      pr['available'] = b['available'];
      _audit(p, actor, b['available'] == true ? 'PRODUCT_BACK' : 'PRODUCT_SOLD_OUT', 'product', pr['id'] as String, {'name': pr['name']});
      return pr;
    }
    if (match(r'/v1/pos/floors/([^/]+)') case final mm? when method == 'PUT') {
      _require(actor, 'MANAGER');
      final f = _list(p, 'floors').firstWhere((x) => x['id'] == mm.group(1), orElse: () => throw _Err(404, 'not_found', 'Floor not found'));
      f['name'] = b['name'] ?? f['name'];
      if (q['active'] == 'false') f['active'] = false;
      return f;
    }
    if (match(r'/v1/pos/tables/([^/]+)') case final mm? when method == 'PUT') {
      _require(actor, 'MANAGER');
      final t = _list(p, 'tables').firstWhere((x) => x['id'] == mm.group(1), orElse: () => throw _Err(404, 'not_found', 'Table not found'));
      for (final k in ['floorId', 'name', 'seats', 'shape', 'x', 'y', 'active']) {
        if (b.containsKey(k)) t[k] = b[k];
      }
      return t;
    }
    if (match(r'/v1/pos/sessions/([^/]+)/(report|cash|close)') case final mm?) {
      final x = _list(p, 'sessions').firstWhere((e) => e['id'] == mm.group(1), orElse: () => throw _Err(404, 'not_found', 'Session not found'));
      if (x['staffId'] != actor['id']) _require(actor, 'MANAGER');
      switch (mm.group(2)) {
        case 'report':
          return _report(p, x);
        case 'cash':
          if (x['status'] != 'OPEN') throw _Err(409, 'session_closed', 'This session is closed');
          final kind = b['kind'] as String;
          final amount = b['amount'] as int;
          if ((b['reason'] as String? ?? '').trim().isEmpty) throw _Err(400, 'reason_required', 'Enter a reason');
          final approver = kind == 'OUT' ? _approve(p, actor, 'MANAGER', (b['approval'] as Map?)?.cast(), 'taking cash out of the drawer') : null;
          if (kind == 'OUT' && _expected(p, x) < amount) throw _Err(422, 'drawer_short', 'There is not enough cash in the drawer');
          _list(p, 'moves').add({'sessionId': x['id'], 'kind': kind, 'amount': amount, 'reason': b['reason'], 'staffName': actor['name'], 'at': _now()});
          _audit(p, actor, 'CASH_$kind', 'session', x['id'] as String, {'amount': amount, 'reason': b['reason'], 'approvedBy': approver?['name']});
          return _report(p, x);
        case 'close':
          if (x['status'] != 'OPEN') throw _Err(409, 'session_closed', 'This session is already closed');
          final counted = b['countedCash'] as int;
          final expected = _expected(p, x);
          final diff = counted - expected;
          if (diff != 0 && (b['note'] as String? ?? '').trim().isEmpty) {
            throw _Err(400, 'note_required', 'The count is off by EGP ${(diff / 100).toStringAsFixed(2)}. Add a note');
          }
          x.addAll({'status': 'CLOSED', 'expectedCash': expected, 'countedCash': counted, 'closeNote': b['note'], 'closedAt': _now()});
          _audit(p, actor, 'SESSION_CLOSED', 'session', x['id'] as String, {'expected': expected, 'counted': counted, 'difference': diff});
          return _report(p, x);
      }
    }
    if (match(r'/v1/pos/kitchen/([^/]+)') case final mm?) {
      final t = _list(p, 'tickets').firstWhere((e) => e['id'] == mm.group(1), orElse: () => throw _Err(404, 'not_found', 'Ticket not found'));
      t['status'] = b['status'];
      t['updatedAt'] = _now();
      final o = (p['orders'] as Map)[t['orderId']] as Map<String, dynamic>;
      final mine = _list(p, 'tickets').where((e) => e['orderId'] == o['id'] && e['status'] != 'VOID').map((e) => e['status']).toSet();
      o['kitchenStatus'] = mine.contains('NEW') ? 'NEW' : mine.contains('PREPARING') ? 'PREPARING' : mine.contains('READY') ? 'READY' : 'DONE';
      _notice(s, m['id'] as String, 'kitchen', {'orderId': o['id'], 'status': b['status']});
      return _kitchen(p, null).where((e) => e['id'] == t['id']).firstOrNull;
    }
    final om = match(r'/v1/pos/orders/([^/]+)(?:/([a-z]+))?');
    if (om != null) return _orderAction(method, om.group(1)!, om.group(2), b, s, m, p, actor);
    return _notFound;
  }

  // ------------------------------------------------------------------ menu and floors

  Map<String, dynamic> _menu(Map<String, dynamic> p, {bool archived = false, bool onlineOnly = false}) => {
        'categories': [for (final c in _list(p, 'categories')) if (!onlineOnly || c['active'] == true) c],
        'products': [
          for (final pr in _list(p, 'products'))
            if ((archived || pr['archived'] != true) && (!onlineOnly || pr['online'] == true)) pr,
        ],
      };

  Map<String, dynamic> _saveProduct(Map<String, dynamic> s, Map<String, dynamic> p, Map<String, dynamic> actor, String? id, Map<String, dynamic> b) {
    final name = (b['name'] as String? ?? '').trim();
    if (name.isEmpty) throw _Err(400, 'invalid_name', 'Enter a product name');
    if ((b['price'] as int? ?? -1) < 0) throw _Err(400, 'invalid_price', 'Enter a price');
    final groups = (b['options'] as List? ?? []).cast<Map>();
    for (final g in groups) {
      final min = g['min'] as int? ?? 0, max = g['max'] as int? ?? 1, n = (g['options'] as List? ?? []).length;
      if ((g['name'] as String? ?? '').isEmpty || n == 0 || min > max || min > n) {
        throw _Err(400, 'invalid_options', 'Check the option group ${g['name'] ?? ''}');
      }
    }
    final existing = id == null ? null : _list(p, 'products').where((x) => x['id'] == id).firstOrNull;
    if (id != null && existing == null) throw _Err(404, 'not_found', 'Product not found');
    final pr = existing ?? {'id': _id(s, 'p')};
    pr.addAll({
      'categoryId': b['categoryId'], 'name': name, 'description': b['description'], 'price': b['price'], 'sku': b['sku'],
      'barcode': b['barcode'], 'imageUrl': b['imageUrl'], 'options': b['options'] ?? [], 'station': b['station'] ?? 'KITCHEN',
      'available': b['available'] ?? true, 'online': b['online'] ?? true, 'trackStock': b['trackStock'] ?? false,
      'stockQty': b['stockQty'], 'sort': b['sort'] ?? 0, 'archived': b['archived'] ?? false,
    });
    if (existing == null) _list(p, 'products').add(pr);
    _audit(p, actor, existing == null ? 'PRODUCT_ADDED' : 'PRODUCT_CHANGED', 'product', pr['id'] as String, {'name': name, 'price': b['price']});
    return pr;
  }

  List<Map<String, dynamic>> _floors(Map<String, dynamic> p) {
    final orders = (p['orders'] as Map).values.cast<Map<String, dynamic>>()
        .where((o) => o['tableId'] != null && ['DRAFT', 'OPEN', 'SUBMITTED'].contains(o['status']));
    return [
      for (final f in _list(p, 'floors'))
        if (f['active'] == true)
          {
            ...f,
            'tables': [
              for (final t in _list(p, 'tables'))
                if (t['floorId'] == f['id'] && t['active'] == true)
                  () {
                    final o = orders.where((o) => o['tableId'] == t['id']).firstOrNull;
                    return {
                      ...t, 'openOrderId': o?['id'], 'openTotal': o?['total'], 'guests': o?['guests'], 'kitchenStatus': o?['kitchenStatus'],
                      'since': o?['createdAt'],
                    };
                  }(),
            ],
          },
    ];
  }

  void _sample(Map<String, dynamic> s, Map<String, dynamic> p, Map<String, dynamic> actor) {
    Map<String, dynamic> g(String id, String name, int min, int max, List<List<Object>> opts) => {
          'id': id, 'name': name, 'min': min, 'max': max, 'options': [for (final o in opts) {'id': o[0], 'name': o[1], 'price': o[2]}],
        };
    final size = g('size', 'Size', 1, 1, [['r', 'Regular', 0], ['l', 'Large', 1500]]);
    final extras = g('extras', 'Extras', 0, 3, [['cheese', 'Extra cheese', 1000], ['egg', 'Egg', 800], ['jalapeno', 'Jalapeño', 500]]);
    final sugar = g('sugar', 'Sugar', 1, 1, [['none', 'No sugar', 0], ['med', 'Medium', 0], ['sweet', 'Sweet', 0]]);
    final data = <List<Object>>[
      ['Grills', '#E4572E', [
        ['Mixed grill plate', 32000, 'KITCHEN', [g('extras', 'Extras', 0, 1, [['cheese', 'Extra cheese', 1000]])]],
        ['Chicken shish tawook', 21000, 'KITCHEN', [size]],
        ['Kofta sandwich', 9500, 'KITCHEN', [extras]],
      ]],
      ['Egyptian classics', '#F3A712', [
        ['Koshari', 6500, 'KITCHEN', [size]],
        ['Ful medames', 4000, 'KITCHEN', [extras]],
        ["Ta'ameya plate", 4500, 'KITCHEN', <Object>[]],
        ['Molokhia with rice', 11000, 'KITCHEN', <Object>[]],
      ]],
      ['Drinks', '#29335C', [
        ['Fresh mango juice', 6000, 'BAR', [size]],
        ['Turkish coffee', 3500, 'BAR', [sugar]],
        ['Mint tea', 2500, 'BAR', [sugar]],
        ['Mineral water', 1500, 'NONE', <Object>[]],
      ]],
      ['Desserts', '#669BBC', [
        ['Om Ali', 7500, 'KITCHEN', <Object>[]],
        ['Basbousa', 5000, 'KITCHEN', <Object>[]],
      ]],
    ];
    for (var ci = 0; ci < data.length; ci++) {
      final cat = {'id': _id(s, 'c'), 'name': data[ci][0], 'color': data[ci][1], 'sort': ci, 'active': true};
      _list(p, 'categories').add(cat);
      final products = data[ci][2] as List;
      for (var pi = 0; pi < products.length; pi++) {
        final x = products[pi] as List;
        _list(p, 'products').add({
          'id': _id(s, 'p'), 'categoryId': cat['id'], 'name': x[0], 'description': null, 'price': x[1], 'station': x[2], 'options': x[3],
          'available': true, 'online': true, 'trackStock': x[0] == 'Mineral water', 'stockQty': x[0] == 'Mineral water' ? 48 : null,
          'sort': pi, 'archived': false,
        });
      }
    }
    if (_list(p, 'floors').isEmpty) {
      final hall = {'id': _id(s, 'f'), 'name': 'Main hall', 'sort': 0, 'active': true};
      final terrace = {'id': _id(s, 'f'), 'name': 'Terrace', 'sort': 1, 'active': true};
      _list(p, 'floors').addAll([hall, terrace]);
      for (var i = 1; i <= 8; i++) {
        _list(p, 'tables').add({
          'id': _id(s, 't'), 'floorId': hall['id'], 'name': '$i', 'seats': i % 4 == 0 ? 6 : 4, 'shape': i % 3 == 0 ? 'ROUND' : 'SQUARE',
          'x': 80 + ((i - 1) % 4) * 230, 'y': 90 + ((i - 1) ~/ 4) * 250, 'qr': 'swntq://table/${_id(s, 'Q').toUpperCase()}', 'active': true,
        });
      }
      for (var i = 1; i <= 4; i++) {
        _list(p, 'tables').add({
          'id': _id(s, 't'), 'floorId': terrace['id'], 'name': 'T$i', 'seats': 2, 'shape': 'ROUND', 'x': 120 + (i - 1) * 220, 'y': 220,
          'qr': 'swntq://table/${_id(s, 'Q').toUpperCase()}', 'active': true,
        });
      }
    }
    _audit(p, actor, 'SAMPLE_MENU_LOADED', 'menu', null);
  }

  // ------------------------------------------------------------------ orders

  PosTaxRules _rules(Map<String, dynamic> settings) => PosTaxRules.fromJson(settings);

  ({int unit, List<Map<String, dynamic>> snapshot, String label}) _price(Map<String, dynamic> pr, List<dynamic> chosen) {
    final product = PosProduct(pr);
    final picks = [for (final c in chosen) Chosen((c as Map)['group'] as String, c['option'] as String)];
    for (final g in product.options) {
      final n = picks.where((c) => c.group == g.id).length;
      if (n < g.min || n > g.max) {
        throw _Err(400, 'options_required', g.isVariant ? 'Choose a ${g.name.toLowerCase()} for ${product.name}' : 'Choose ${g.min} to ${g.max} of ${g.name}');
      }
    }
    for (final c in picks) {
      final g = product.options.where((g) => g.id == c.group).firstOrNull;
      if (g == null || g.options.every((o) => o.id != c.option)) throw _Err(400, 'invalid_option', 'Unknown option');
    }
    final r = priceWithOptions(product, picks);
    return (unit: r.unitPrice, snapshot: r.snapshot, label: r.label);
  }

  int _reserved(Map<String, dynamic> p, String productId, String exceptOrder) => (p['orders'] as Map).values
      .cast<Map<String, dynamic>>()
      .where((o) => o['id'] != exceptOrder && ['DRAFT', 'OPEN', 'PLACED', 'SUBMITTED'].contains(o['status']))
      .expand((o) => (o['lines'] as List).cast<Map<String, dynamic>>())
      .where((l) => l['productId'] == productId && l['voided'] != true)
      .fold<int>(0, (a, l) => a + (l['qty'] as int));

  void _recompute(Map<String, dynamic> p, Map<String, dynamic> o) {
    final lines = (o['lines'] as List).cast<Map<String, dynamic>>().where((l) => l['voided'] != true);
    final t = PosPricing.totals([for (final l in lines) l['total'] as int], o['discountBps'] as int, o['service'] == 'DINE_IN', _rules(p['settings'] as Map<String, dynamic>));
    o.addAll({'subtotal': t.subtotal, 'discount': t.discount, 'serviceCharge': t.serviceCharge, 'tax': t.tax, 'total': t.total});
  }

  Map<String, dynamic> _orderView(Map<String, dynamic> s, Map<String, dynamic> p, Map<String, dynamic> o) {
    final table = o['tableId'] == null ? null : _list(p, 'tables').where((t) => t['id'] == o['tableId']).firstOrNull;
    final m = (s['merchants'] as Map)[o['merchantId']] as Map?;
    return {
      ...o, 'tableName': table?['name'], 'due': max(0, (o['total'] as int) - (o['paid'] as int)), 'merchantName': m?['name'],
      'qr': o['intentId'] == null ? null : 'swntq://pay/i/${o['intentId']}',
    };
  }

  Map<String, dynamic> _newOrder(Map<String, dynamic> s, Map<String, dynamic> p, String id, String merchantId, String channel, String service) => {
        'id': id, 'merchantId': merchantId, 'number': (_next(p, 'ORDER') - 1) % 999 + 1, 'channel': channel, 'service': service, 'status': 'DRAFT',
        'tableId': null, 'guests': null, 'sessionId': null, 'staffName': null, 'customerName': null, 'customerId': null, 'note': null,
        'discountBps': 0, 'subtotal': 0, 'discount': 0, 'serviceCharge': 0, 'tax': 0, 'total': 0, 'paid': 0, 'refunded': 0,
        'receiptNo': null, 'businessDate': null, 'kitchenStatus': null, 'acceptBy': null, 'createdAt': _now(), 'paidAt': null,
        'version': 0, 'lines': <dynamic>[], 'payments': <dynamic>[], 'refunds': <dynamic>[], 'intentId': null,
      };

  void _ticket(Map<String, dynamic> s, Map<String, dynamic> p, Map<String, dynamic> o, List<(Map<String, dynamic>, int)> items) {
    final byStation = <String, List<(Map<String, dynamic>, int)>>{};
    for (final it in items) {
      if (it.$1['station'] == 'NONE' || it.$2 == 0) continue;
      (byStation[it.$1['station'] as String] ??= []).add(it);
    }
    for (final e in byStation.entries) {
      final seq = _list(p, 'tickets').where((t) => t['orderId'] == o['id']).length + 1;
      _list(p, 'tickets').add({
        'id': _id(s, 'k'), 'orderId': o['id'], 'seq': seq, 'station': e.key, 'status': 'NEW', 'createdAt': _now(), 'updatedAt': _now(),
        'lines': [for (final (l, q) in e.value) {'name': l['name'], 'qty': q, 'options': l['options'], 'note': l['note']}],
      });
      for (final (l, q) in e.value) {
        if (q > 0) l['sentQty'] = (l['sentQty'] as int) + q;
      }
    }
    if (byStation.isNotEmpty) {
      o['kitchenStatus'] = 'NEW';
      _notice(s, o['merchantId'] as String, 'kitchen', {'orderId': o['id']});
    }
  }

  List<Map<String, dynamic>> _kitchen(Map<String, dynamic> p, String? station) {
    final cutoff = DateTime.now().subtract(const Duration(minutes: 15));
    return [
      for (final t in _list(p, 'tickets'))
        if ((station == null || t['station'] == station) &&
            (['NEW', 'PREPARING', 'READY'].contains(t['status']) || (t['status'] == 'DONE' && DateTime.parse(t['updatedAt'] as String).isAfter(cutoff))))
          () {
            final o = (p['orders'] as Map)[t['orderId']] as Map<String, dynamic>;
            final table = o['tableId'] == null ? null : _list(p, 'tables').where((x) => x['id'] == o['tableId']).firstOrNull;
            return {
              ...t, 'orderNumber': o['number'], 'tableName': table?['name'], 'service': o['service'], 'channel': o['channel'],
              'customerName': o['customerName'], 'note': o['note'],
            };
          }(),
    ];
  }

  String _businessDate(Map<String, dynamic> settings) =>
      DateTime.now().subtract(Duration(hours: settings['dayStartHour'] as int? ?? 4)).toIso8601String().substring(0, 10);

  Future<Object?> _orderAction(String method, String id, String? action, Map<String, dynamic> b, Map<String, dynamic> s, Map<String, dynamic> m,
      Map<String, dynamic> p, Map<String, dynamic> actor) async {
    final orders = p['orders'] as Map<String, dynamic>;
    var o = orders[id] as Map<String, dynamic>?;
    final settings = p['settings'] as Map<String, dynamic>;
    Map<String, dynamic> view() => _orderView(s, p, orders[id] as Map<String, dynamic>);
    void needOpen() {
      if (o == null) throw _Err(404, 'not_found', 'Order not found');
      if (!['DRAFT', 'OPEN'].contains(o['status'])) throw _Err(409, 'order_closed', 'This order is ${(o['status'] as String).toLowerCase()}');
    }

    if (action == null && method == 'GET') {
      if (o == null) throw _Err(404, 'not_found', 'Order not found');
      return view();
    }
    if (action == null && method == 'PUT') {
      if (o != null) needOpen();
      final service = b['service'] as String? ?? 'DINE_IN';
      final tableId = service == 'TAKEAWAY' ? null : (b['tableId'] ?? o?['tableId']) as String?;
      if (service == 'DINE_IN' && tableId == null) throw _Err(400, 'table_required', 'Choose a table');
      final lines = (b['lines'] as List? ?? []).cast<Map<String, dynamic>>();
      final maxDiscount = [b['discountBps'] as int? ?? 0, for (final l in lines) l['discountBps'] as int? ?? 0].reduce(max);
      final oldMax = o == null ? 0 : [o['discountBps'] as int, for (final l in (o['lines'] as List)) (l as Map)['discountBps'] as int].reduce(max);
      final approval = (b['approval'] as Map?)?.cast<String, dynamic>();
      Map<String, dynamic>? approver;
      if (maxDiscount > (settings['discountApprovalBps'] as int) && maxDiscount > oldMax) {
        approver = _approve(p, actor, 'MANAGER', approval, 'a discount of ${maxDiscount ~/ 100}%');
      }
      if (o == null) {
        o = _newOrder(s, p, id, m['id'] as String, 'POS', service)..['staffName'] = actor['name'];
        orders[id] = o;
        _audit(p, actor, 'ORDER_OPENED', 'order', id, {'number': o['number'], 'service': service});
      }
      final old = {for (final l in (o['lines'] as List).cast<Map<String, dynamic>>()) l['id']: l};
      final incoming = {for (final l in lines) l['id']: l};
      final voids = <(Map<String, dynamic>, int)>[];
      for (final ol in old.values.where((l) => l['voided'] != true)) {
        final n = incoming[ol['id']];
        final newQty = n?['qty'] as int? ?? 0;
        if (newQty < (ol['sentQty'] as int)) {
          approver ??= _approve(p, actor, 'MANAGER', approval, 'removing ${ol['name']} already sent to the kitchen');
          voids.add((ol, newQty - (ol['sentQty'] as int)));
        }
        if (n == null) {
          if ((ol['sentQty'] as int) > 0) {
            ol['voided'] = true;
            ol['voidReason'] = 'Removed';
            ol['sentQty'] = 0;
          } else {
            (o['lines'] as List).remove(ol);
          }
          _audit(p, actor, (ol['voided'] == true) ? 'LINE_VOIDED' : 'LINE_REMOVED', 'order', id, {'product': ol['name'], 'approvedBy': approver?['name']});
        }
      }
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final pr = _list(p, 'products').where((x) => x['id'] == l['productId']).firstOrNull ?? (throw _Err(404, 'not_found', 'Product not found'));
        final qty = l['qty'] as int;
        final prev = old[l['id']];
        final added = qty - (prev?['qty'] as int? ?? 0);
        if (added > 0 && (pr['available'] != true || pr['archived'] == true)) throw _Err(422, 'product_unavailable', '${pr['name']} is sold out');
        if (pr['trackStock'] == true && added > 0 && ((pr['stockQty'] as int?) ?? 0) < _reserved(p, pr['id'] as String, id) + qty) {
          throw _Err(422, 'out_of_stock', 'Not enough ${pr['name']} in stock');
        }
        final price = _price(pr, l['options'] as List? ?? []);
        final line = prev ?? <String, dynamic>{'id': l['id'], 'productId': pr['id'], 'sentQty': 0, 'refundedQty': 0, 'voided': false};
        line.addAll({
          'name': price.label, 'qty': qty, 'unitPrice': price.unit, 'options': price.snapshot, 'note': l['note'],
          'discountBps': l['discountBps'] ?? 0, 'total': PosPricing.lineTotal(price.unit, qty, l['discountBps'] as int? ?? 0),
          'station': pr['station'], 'sort': i, 'sentQty': min(line['sentQty'] as int, qty),
        });
        if (prev == null) (o['lines'] as List).add(line);
      }
      (o['lines'] as List).sort((a, b) => ((a as Map)['sort'] as int? ?? 0).compareTo((b as Map)['sort'] as int? ?? 0));
      if (voids.isNotEmpty) _ticket(s, p, o, voids);
      o.addAll({'service': service, 'tableId': tableId, 'guests': b['guests'] ?? o['guests'], 'note': b['note'], 'discountBps': b['discountBps'] ?? 0});
      o['version'] = (o['version'] as int) + 1;
      _recompute(p, o);
      if ((o['total'] as int) < (o['paid'] as int)) throw _Err(422, 'below_paid', 'The order total cannot go below what was already paid');
      _notice(s, m['id'] as String, 'tables', {'orderId': id});
      return view();
    }
    if (o == null) throw _Err(404, 'not_found', 'Order not found');
    final lines = (o['lines'] as List).cast<Map<String, dynamic>>();
    switch (action) {
      case 'send':
        if (!['DRAFT', 'OPEN', 'PAID'].contains(o['status'])) throw _Err(409, 'order_closed', 'This order is closed');
        final pending = [for (final l in lines) if (l['voided'] != true && (l['qty'] as int) > (l['sentQty'] as int)) (l, (l['qty'] as int) - (l['sentQty'] as int))];
        _ticket(s, p, o, pending);
        for (final l in lines) {
          if (l['voided'] != true) l['sentQty'] = l['qty'];
        }
        if (pending.isNotEmpty) _audit(p, actor, 'SENT_TO_KITCHEN', 'order', id, {'items': pending.fold<int>(0, (a, e) => a + e.$2)});
        if (o['status'] == 'DRAFT') o['status'] = 'OPEN';
        return view();
      case 'transfer':
        needOpen();
        o['tableId'] = b['tableId'];
        o['service'] = 'DINE_IN';
        _audit(p, actor, 'ORDER_MOVED', 'order', id);
        return view();
      case 'split':
        needOpen();
        if ((o['paid'] as int) > 0) throw _Err(409, 'order_partly_paid', 'Split before taking any payment');
        final n = _newOrder(s, p, b['newOrderId'] as String, m['id'] as String, 'POS', o['service'] as String)
          ..addAll({'status': o['status'], 'tableId': o['tableId'], 'staffName': actor['name']});
        for (final mv in (b['lines'] as List).cast<Map>()) {
          final l = lines.firstWhere((x) => x['id'] == mv['lineId'], orElse: () => throw _Err(404, 'not_found', 'Line not found'));
          final qty = mv['qty'] as int;
          if (qty < 1 || qty > (l['qty'] as int)) throw _Err(400, 'invalid_qty', 'Cannot move $qty of ${l['name']}');
          final sentMoved = min(qty, l['sentQty'] as int);
          final moved = {...l, 'id': qty == l['qty'] ? l['id'] : _id(s, 'l'), 'qty': qty, 'sentQty': sentMoved,
            'total': PosPricing.lineTotal(l['unitPrice'] as int, qty, l['discountBps'] as int)};
          (n['lines'] as List).add(moved);
          if (qty == l['qty']) {
            lines.remove(l);
          } else {
            l['qty'] = (l['qty'] as int) - qty;
            l['sentQty'] = (l['sentQty'] as int) - sentMoved;
            l['total'] = PosPricing.lineTotal(l['unitPrice'] as int, l['qty'] as int, l['discountBps'] as int);
          }
        }
        orders[n['id'] as String] = n;
        _recompute(p, o);
        _recompute(p, n);
        _audit(p, actor, 'ORDER_SPLIT', 'order', id, {'newOrder': n['id']});
        return _orderView(s, p, n);
      case 'cancel':
        needOpen();
        if ((o['paid'] as int) > 0) throw _Err(409, 'order_partly_paid', 'Refund the payments before cancelling');
        final sent = [for (final l in lines) if (l['voided'] != true && (l['sentQty'] as int) > 0) (l, -(l['sentQty'] as int))];
        final approver = sent.isNotEmpty ? _approve(p, actor, 'MANAGER', (b['approval'] as Map?)?.cast(), 'cancelling an order the kitchen has') : null;
        _ticket(s, p, o, sent);
        o['status'] = 'CANCELLED';
        _cancelIntents(s, id);
        _audit(p, actor, 'ORDER_CANCELLED', 'order', id, {'reason': b['reason'], 'approvedBy': approver?['name']});
        return view();
      case 'payments':
        if ((o['payments'] as List).any((x) => (x as Map)['id'] == b['id'])) return view();
        needOpen();
        if (lines.every((l) => l['voided'] == true)) throw _Err(400, 'order_empty', 'Add items first');
        final session = _openSession(p, actor) ?? (throw _Err(422, 'session_required', 'Open your cash drawer (session) first'));
        final amount = b['amount'] as int;
        final due = (o['total'] as int) - (o['paid'] as int);
        if (amount <= 0 || amount > due) throw _Err(400, 'invalid_amount', 'Take between EGP 0.01 and the amount due');
        final tendered = b['tendered'] as int? ?? amount;
        if (tendered < amount) throw _Err(400, 'tendered_too_low', 'The cash handed over is less than the amount');
        (o['payments'] as List).add({
          'id': b['id'], 'method': 'CASH', 'amount': amount, 'tendered': tendered, 'change': tendered - amount, 'staffName': actor['name'],
          'at': _now(), 'sessionId': session['id'],
        });
        o['paid'] = (o['paid'] as int) + amount;
        o['sessionId'] ??= session['id'];
        _audit(p, actor, 'PAYMENT_CASH', 'order', id, {'amount': amount, 'tendered': tendered});
        _finalize(s, p, o, actor);
        return view();
      case 'qr':
        needOpen();
        if (lines.every((l) => l['voided'] == true)) throw _Err(400, 'order_empty', 'Add items first');
        final session = _openSession(p, actor) ?? (throw _Err(422, 'session_required', 'Open your cash drawer (session) first'));
        final due = (o['total'] as int) - (o['paid'] as int);
        final amount = b['amount'] as int? ?? due;
        if (amount <= 0 || amount > due) throw _Err(400, 'invalid_amount', 'Ask for between EGP 0.01 and the amount due');
        _cancelIntents(s, id);
        final intentId = _id(s, 'i');
        final table = o['tableId'] == null ? null : _list(p, 'tables').where((t) => t['id'] == o!['tableId']).firstOrNull;
        (s['intents'] as Map)[intentId] = {
          'id': intentId, 'merchantId': m['id'], 'amount': amount, 'note': 'Order #${o['number']}${table == null ? '' : ' · Table ${table['name']}'}',
          'status': 'OPEN', 'qr': 'swntq://pay/i/$intentId', 'orderId': id, 'sessionId': session['id'], 'staffName': actor['name'],
          'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 5)).toIso8601String(),
        };
        return {'intentId': intentId, 'qr': 'swntq://pay/i/$intentId', 'amount': amount, 'orderId': id,
          'expiresAt': ((s['intents'] as Map)[intentId] as Map)['expiresAt']};
      case 'refunds':
        if ((o['refunds'] as List).any((x) => (x as Map)['id'] == b['id'])) return view();
        if (o['status'] != 'PAID') throw _Err(409, 'order_not_paid', 'Only paid orders can be refunded');
        if ((b['reason'] as String? ?? '').trim().isEmpty) throw _Err(400, 'reason_required', 'Enter the reason for the refund');
        final approver = _approve(p, actor, 'MANAGER', (b['approval'] as Map?)?.cast(), 'a refund');
        var amount = 0;
        final rl = (b['lines'] as List? ?? []).cast<Map>();
        for (final r in rl) {
          final l = lines.firstWhere((x) => x['id'] == r['lineId'], orElse: () => throw _Err(404, 'not_found', 'Line not found'));
          final qty = r['qty'] as int;
          if (qty < 1 || qty > (l['qty'] as int) - (l['refundedQty'] as int)) throw _Err(400, 'invalid_qty', 'Cannot refund $qty of ${l['name']}');
          final sub = o['subtotal'] as int;
          amount += sub == 0 ? 0 : ((PosPricing.lineTotal(l['unitPrice'] as int, qty, l['discountBps'] as int) * (o['total'] as int) + sub ~/ 2) / sub).floor();
        }
        if (rl.isEmpty) amount = b['amount'] as int? ?? (throw _Err(400, 'nothing_to_refund', 'Choose items or an amount'));
        amount = min(amount, (o['paid'] as int) - (o['refunded'] as int));
        if (amount <= 0) throw _Err(422, 'refund_too_large', 'Nothing left to refund on this order');
        final method = b['method'] as String? ?? 'CASH';
        String? sessionId;
        if (method == 'CASH') {
          final session = _openSession(p, actor) ?? (throw _Err(422, 'session_required', 'Open your cash drawer (session) first'));
          if (_expected(p, session) < amount) throw _Err(422, 'drawer_short', 'There is not enough cash in the drawer');
          sessionId = session['id'] as String;
        } else {
          final swntq = (o['payments'] as List).cast<Map>().where((x) => x['method'] == 'SWNTQ').fold<int>(0, (a, x) => a + (x['amount'] as int));
          final refundedSwntq = (o['refunds'] as List).cast<Map>().where((x) => x['method'] == 'SWNTQ').fold<int>(0, (a, x) => a + (x['amount'] as int));
          if (swntq - refundedSwntq < amount) {
            throw _Err(422, 'refund_method', 'Only EGP ${((swntq - refundedSwntq) / 100).toStringAsFixed(2)} was paid with SWNTQ; refund the rest in cash');
          }
          _walletRefund(s, m, o, amount, 'Refund order #${o['number']}');
        }
        for (final r in rl) {
          final l = lines.firstWhere((x) => x['id'] == r['lineId']);
          l['refundedQty'] = (l['refundedQty'] as int) + (r['qty'] as int);
        }
        (o['refunds'] as List).add({
          'id': b['id'], 'creditNoteNo': _next(p, 'CREDIT_NOTE'), 'method': method, 'amount': amount, 'reason': b['reason'],
          'staffName': actor['name'], 'at': _now(), 'sessionId': sessionId,
        });
        o['refunded'] = (o['refunded'] as int) + amount;
        _audit(p, actor, 'REFUND', 'order', id, {'amount': amount, 'method': method, 'reason': b['reason'], 'approvedBy': approver['name']});
        return view();
      case 'accept':
        if (o['status'] != 'SUBMITTED') throw _Err(409, 'order_not_waiting', 'This order is ${(o['status'] as String).toLowerCase()}');
        o['status'] = 'OPEN';
        o['staffName'] = actor['name'];
        o['acceptBy'] = null;
        _audit(p, actor, 'ONLINE_ORDER_ACCEPTED', 'order', id, {'number': o['number']});
        _finalize(s, p, o, actor);
        return view();
      case 'reject':
        if (o['status'] != 'SUBMITTED') throw _Err(409, 'order_not_waiting', 'This order is ${(o['status'] as String).toLowerCase()}');
        _closeWithRefund(s, m, p, o, 'REJECTED', (b['reason'] as String?)?.trim().isNotEmpty == true ? b['reason'] as String : 'Rejected by the shop');
        _audit(p, actor, 'ONLINE_ORDER_REJECTED', 'order', id, {'reason': b['reason']});
        return view();
    }
    return _notFound;
  }

  void _cancelIntents(Map<String, dynamic> s, String orderId) {
    for (final i in (s['intents'] as Map).values.cast<Map<String, dynamic>>()) {
      if (i['orderId'] == orderId && i['status'] == 'OPEN') i['status'] = 'CANCELLED';
    }
  }

  void _finalize(Map<String, dynamic> s, Map<String, dynamic> p, Map<String, dynamic> o, Map<String, dynamic>? actor) {
    if ((o['paid'] as int) < (o['total'] as int) || !['DRAFT', 'OPEN'].contains(o['status'])) return;
    final lines = (o['lines'] as List).cast<Map<String, dynamic>>();
    final pending = [for (final l in lines) if (l['voided'] != true && (l['qty'] as int) > (l['sentQty'] as int)) (l, (l['qty'] as int) - (l['sentQty'] as int))];
    _ticket(s, p, o, pending);
    for (final l in lines) {
      if (l['voided'] != true) l['sentQty'] = l['qty'];
    }
    final session = o['sessionId'] == null ? null : _list(p, 'sessions').where((x) => x['id'] == o['sessionId']).firstOrNull;
    o.addAll({'status': 'PAID', 'receiptNo': _next(p, 'RECEIPT'), 'paidAt': _now(),
      'businessDate': session?['businessDate'] ?? _businessDate(p['settings'] as Map<String, dynamic>)});
    for (final l in lines.where((l) => l['voided'] != true)) {
      final pr = _list(p, 'products').where((x) => x['id'] == l['productId']).firstOrNull;
      if (pr != null && pr['trackStock'] == true) pr['stockQty'] = max(0, ((pr['stockQty'] as int?) ?? 0) - (l['qty'] as int));
    }
    _audit(p, actor, 'ORDER_PAID', 'order', o['id'] as String, {'receipt': o['receiptNo'], 'total': o['total']});
    _notice(s, o['merchantId'] as String, 'tables', {'orderId': o['id']});
  }

  /// Money back to the customer's SWNTQ balance, taken from the merchant's pending balance (fee returned in proportion).
  void _walletRefund(Map<String, dynamic> s, Map<String, dynamic> m, Map<String, dynamic> o, int amount, String description) {
    final payment = (o['payments'] as List).cast<Map>().where((x) => x['method'] == 'SWNTQ').lastOrNull;
    final payerId = o['customerId'] as String? ?? payment?['payerId'] as String?;
    if (payerId == null) return;
    final u = (s['users'] as Map)[payerId] as Map<String, dynamic>;
    final fee = DemoBackend.merchantFee(amount);
    final merchant = (s['merchants'] as Map)[m['id']] as Map<String, dynamic>;
    merchant['pending'] = (merchant['pending'] as int) - (amount - fee);
    u['balance'] = (u['balance'] as int) + amount;
    _line(s, payerId, {'type': 'REFUND', 'side': 'CREDIT', 'amount': amount, 'at': _now(), 'description': '${m['name']}: $description'});
  }

  void _closeWithRefund(Map<String, dynamic> s, Map<String, dynamic> m, Map<String, dynamic> p, Map<String, dynamic> o, String status, String reason) {
    o['status'] = status;
    o['acceptBy'] = null;
    final paid = (o['payments'] as List).cast<Map>().where((x) => x['method'] == 'SWNTQ').fold<int>(0, (a, x) => a + (x['amount'] as int));
    if (paid > 0) {
      _walletRefund(s, m, o, paid, reason);
      (o['refunds'] as List).add({'id': _id(s, 'r'), 'creditNoteNo': _next(p, 'CREDIT_NOTE'), 'method': 'SWNTQ', 'amount': paid, 'reason': reason,
        'staffName': null, 'at': _now()});
      o['refunded'] = (o['refunded'] as int) + paid;
    }
    _notice(s, m['id'] as String, 'order_cancelled', {'orderId': o['id'], 'number': o['number']});
  }

  /// Called from the payment flow when a payment request that belongs to an order is paid.
  void _onIntentPaid(Map<String, dynamic> s, Map<String, dynamic> intent, Map<String, dynamic> payer, String paymentId) {
    final orderId = intent['orderId'] as String?;
    if (orderId == null) return;
    final p = _pos(s, intent['merchantId'] as String);
    final o = (p['orders'] as Map)[orderId] as Map<String, dynamic>?;
    if (o == null) return;
    final online = o['channel'] == 'ONLINE';
    if ((online && o['status'] != 'PLACED') || (!online && !['DRAFT', 'OPEN'].contains(o['status']))) {
      throw _Err(409, 'order_closed', 'This order is ${(o['status'] as String).toLowerCase()} and cannot be paid');
    }
    final amount = intent['amount'] as int;
    (o['payments'] as List).add({
      'id': _id(s, 'pp'), 'method': 'SWNTQ', 'amount': amount, 'tendered': null, 'change': null, 'staffName': intent['staffName'],
      'at': _now(), 'sessionId': intent['sessionId'], 'payerId': payer['id'], 'paymentId': paymentId,
    });
    o['paid'] = (o['paid'] as int) + amount;
    o['sessionId'] ??= intent['sessionId'];
    o['customerId'] ??= payer['id'];
    _audit(p, null, 'PAYMENT_SWNTQ', 'order', orderId, {'amount': amount, 'payer': payer['fullName']});
    if (online) {
      final minutes = (p['settings'] as Map)['acceptMinutes'] as int? ?? 5;
      o['status'] = 'SUBMITTED';
      o['acceptBy'] = DateTime.now().toUtc().add(Duration(minutes: minutes)).toIso8601String();
      _notice(s, intent['merchantId'] as String, 'order_submitted', {'orderId': orderId, 'number': o['number'], 'total': o['total']});
    } else {
      _finalize(s, p, o, null);
    }
  }

  // ------------------------------------------------------------------ sessions

  int _expected(Map<String, dynamic> p, Map<String, dynamic> x) {
    final orders = (p['orders'] as Map).values.cast<Map<String, dynamic>>();
    final cash = orders.expand((o) => (o['payments'] as List).cast<Map>()).where((e) => e['sessionId'] == x['id'] && e['method'] == 'CASH')
        .fold<int>(0, (a, e) => a + (e['amount'] as int));
    final refunds = orders.expand((o) => (o['refunds'] as List).cast<Map>()).where((e) => e['sessionId'] == x['id'] && e['method'] == 'CASH')
        .fold<int>(0, (a, e) => a + (e['amount'] as int));
    final moves = _list(p, 'moves').where((e) => e['sessionId'] == x['id'])
        .fold<int>(0, (a, e) => a + (e['kind'] == 'IN' ? e['amount'] as int : -(e['amount'] as int)));
    return (x['openingCash'] as int) + cash - refunds + moves;
  }

  Map<String, dynamic>? _sessionView(Map<String, dynamic> p, Map<String, dynamic>? x) {
    if (x == null) return null;
    final e = x['expectedCash'] as int?, c = x['countedCash'] as int?;
    return {...x, 'difference': e != null && c != null ? c - e : null};
  }

  Map<String, dynamic> _report(Map<String, dynamic> p, Map<String, dynamic> x) {
    final orders = (p['orders'] as Map).values.cast<Map<String, dynamic>>().where((o) => o['sessionId'] == x['id']).toList();
    final paid = orders.where((o) => o['status'] == 'PAID').toList();
    int sumPay(String method) => orders.expand((o) => (o['payments'] as List).cast<Map>())
        .where((e) => e['sessionId'] == x['id'] && e['method'] == method).fold<int>(0, (a, e) => a + (e['amount'] as int));
    int sumRefund(String method) => orders.expand((o) => (o['refunds'] as List).cast<Map>())
        .where((e) => e['method'] == method && (method == 'SWNTQ' || e['sessionId'] == x['id'])).fold<int>(0, (a, e) => a + (e['amount'] as int));
    final moves = _list(p, 'moves').where((e) => e['sessionId'] == x['id']).toList();
    final top = <String, Map<String, dynamic>>{};
    for (final l in paid.expand((o) => (o['lines'] as List).cast<Map<String, dynamic>>()).where((l) => l['voided'] != true)) {
      final t = top[l['name'] as String] ??= {'name': l['name'], 'qty': 0, 'total': 0};
      t['qty'] = (t['qty'] as int) + (l['qty'] as int);
      t['total'] = (t['total'] as int) + (l['total'] as int);
    }
    int sum(String k) => paid.fold<int>(0, (a, o) => a + (o[k] as int));
    return {
      'session': _sessionView(p, x), 'kind': x['status'] == 'OPEN' ? 'X' : 'Z', 'orders': paid.length, 'gross': sum('subtotal'),
      'discounts': sum('discount'), 'serviceCharge': sum('serviceCharge'), 'tax': sum('tax'), 'cashSales': sumPay('CASH'),
      'swntqSales': sumPay('SWNTQ'), 'cashRefunds': sumRefund('CASH'), 'swntqRefunds': sumRefund('SWNTQ'),
      'cashIn': moves.where((e) => e['kind'] == 'IN').fold<int>(0, (a, e) => a + (e['amount'] as int)),
      'cashOut': moves.where((e) => e['kind'] == 'OUT').fold<int>(0, (a, e) => a + (e['amount'] as int)),
      'expectedCash': x['expectedCash'] ?? _expected(p, x), 'moves': moves,
      'topProducts': (top.values.toList()..sort((a, b) => (b['total'] as int).compareTo(a['total'] as int))).take(10).toList(),
      'voids': orders.expand((o) => (o['lines'] as List).cast<Map>()).where((l) => l['voided'] == true).length,
    };
  }

  Map<String, dynamic> _sales(Map<String, dynamic> p, String from, String to) {
    final paid = (p['orders'] as Map).values.cast<Map<String, dynamic>>().where((o) =>
        o['status'] == 'PAID' && (o['businessDate'] as String).compareTo(from) >= 0 && (o['businessDate'] as String).compareTo(to) <= 0).toList();
    int sum(String k) => paid.fold<int>(0, (a, o) => a + (o[k] as int));
    Map<String, Map<String, dynamic>> group(Iterable<(String, int, int)> rows, String k) {
      final out = <String, Map<String, dynamic>>{};
      for (final (key, n, total) in rows) {
        final g = out[key] ??= {k: key, 'count': 0, 'total': 0};
        g['count'] = (g['count'] as int) + n;
        g['total'] = (g['total'] as int) + total;
      }
      return out;
    }

    final byDay = group(paid.map((o) => (o['businessDate'] as String, 1, o['total'] as int)), 'date');
    final byMethod = group(paid.expand((o) => (o['payments'] as List).cast<Map>()).map((e) => (e['method'] as String, 1, e['amount'] as int)), 'method');
    final byProduct = group(paid.expand((o) => (o['lines'] as List).cast<Map>()).where((l) => l['voided'] != true)
        .map((l) => (l['name'] as String, l['qty'] as int, l['total'] as int)), 'name');
    final byStaff = group(paid.map((o) => (o['staffName'] as String? ?? 'Online', 1, o['total'] as int)), 'name');
    final byChannel = group(paid.map((o) => ('${o['channel']}·${o['service']}', 1, o['total'] as int)), 'channel');
    List<Map<String, dynamic>> sorted(Map<String, Map<String, dynamic>> m, {bool byKey = false}) =>
        m.values.toList()..sort((a, b) => byKey ? (a.values.first as String).compareTo(b.values.first as String) : (b['total'] as int).compareTo(a['total'] as int));
    return {
      'from': from, 'to': to,
      'totals': {'orders': paid.length, 'subtotal': sum('subtotal'), 'discounts': sum('discount'), 'serviceCharge': sum('serviceCharge'),
        'tax': sum('tax'), 'total': sum('total'), 'refunded': sum('refunded'), 'net': sum('total') - sum('refunded')},
      'byDay': [for (final d in sorted(byDay, byKey: true)) {'date': d['date'], 'orders': d['count'], 'total': d['total']}],
      'byMethod': [for (final d in sorted(byMethod)) {'method': d['method'], 'count': d['count'], 'amount': d['total']}],
      'byProduct': [for (final d in sorted(byProduct).take(50)) {'name': d['name'], 'qty': d['count'], 'total': d['total']}],
      'byStaff': [for (final d in sorted(byStaff)) {'name': d['name'], 'orders': d['count'], 'total': d['total']}],
      'byChannel': [
        for (final d in sorted(byChannel))
          {'channel': (d['channel'] as String).split('·')[0], 'service': (d['channel'] as String).split('·')[1], 'orders': d['count'], 'total': d['total']},
      ],
    };
  }

  // ------------------------------------------------------------------ customer app

  Future<Object?> _shopRoute(String method, String path, Map<String, dynamic>? b, Map<String, dynamic> s, Map<String, dynamic> u) async {
    final merchants = (s['merchants'] as Map).values.cast<Map<String, dynamic>>();
    bool isOpen(Map<String, dynamic> settings) => _isOpen(settings);
    if (method == 'GET' && path == '/v1/shops') {
      return [
        for (final m in merchants)
          if ((_pos(s, m['id'] as String)['settings'] as Map)['onlineOrdering'] == true)
            {'id': m['id'], 'name': m['name'], 'category': m['category'], 'code': m['staticQrCode'],
              'open': isOpen((_pos(s, m['id'] as String)['settings'] as Map).cast())},
      ];
    }
    if (method == 'POST' && path == '/v1/shops/table') {
      final code = (b!['qr'] as String).trim();
      for (final m in merchants) {
        final t = _list(_pos(s, m['id'] as String), 'tables').where((t) => t['qr'] == code && t['active'] == true).firstOrNull;
        if (t != null) return {'shopCode': m['staticQrCode'], 'shopName': m['name'], 'tableName': t['name'], 'tableQr': t['qr']};
      }
      throw _Err(404, 'not_found', 'Table not found');
    }
    final shop = RegExp(r'^/v1/shops/([^/]+)$').firstMatch(path);
    if (method == 'GET' && shop != null) {
      final m = _merchantByCode(s, shop.group(1)!) ?? (throw _Err(404, 'not_found', 'Shop not found'));
      final p = _pos(s, m['id'] as String);
      final st = (p['settings'] as Map).cast<String, dynamic>();
      if (st['onlineOrdering'] != true) throw _Err(404, 'not_found', 'Shop not found');
      return {'id': m['id'], 'name': m['name'], 'category': m['category'], 'code': m['staticQrCode'], 'open': isOpen(st),
        'openingHours': st['openingHours'], 'pricesIncludeTax': st['pricesIncludeTax'], 'taxBps': st['taxBps'], 'serviceBps': st['serviceBps'],
        'menu': _menu(p, onlineOnly: true)};
    }
    Iterable<(Map<String, dynamic>, Map<String, dynamic>)> mine() sync* {
      for (final m in merchants) {
        final p = _pos(s, m['id'] as String);
        for (final o in (p['orders'] as Map).values.cast<Map<String, dynamic>>()) {
          if (o['customerId'] == u['id'] && o['channel'] == 'ONLINE') yield (p, o);
        }
      }
    }
    if (method == 'GET' && path == '/v1/orders') {
      final all = mine().toList()..sort((a, b) => (b.$2['createdAt'] as String).compareTo(a.$2['createdAt'] as String));
      return [for (final (p, o) in all) _orderView(s, p, o)];
    }
    if (method == 'POST' && path == '/v1/orders') {
      final id = b!['id'] as String;
      for (final (p, o) in mine()) {
        if (o['id'] == id) return _orderView(s, p, o);
      }
      Map<String, dynamic>? m;
      String? tableId;
      if (b['tableQr'] != null) {
        for (final mm in merchants) {
          final t = _list(_pos(s, mm['id'] as String), 'tables').where((t) => t['qr'] == b['tableQr'] && t['active'] == true).firstOrNull;
          if (t != null) {
            m = mm;
            tableId = t['id'] as String;
          }
        }
        if (m == null) throw _Err(404, 'not_found', 'Table not found');
      } else {
        m = _merchantByCode(s, b['merchantCode'] as String? ?? '') ?? (throw _Err(404, 'not_found', 'Shop not found'));
      }
      final p = _pos(s, m['id'] as String);
      final st = (p['settings'] as Map).cast<String, dynamic>();
      if (st['onlineOrdering'] != true) throw _Err(422, 'ordering_off', 'This shop does not take orders in the app');
      if (!isOpen(st)) throw _Err(422, 'shop_closed', 'This shop is closed now');
      final lines = (b['lines'] as List? ?? []).cast<Map<String, dynamic>>();
      if (lines.isEmpty) throw _Err(400, 'order_empty', 'Add items first');
      final o = _newOrder(s, p, id, m['id'] as String, 'ONLINE', tableId != null ? 'DINE_IN' : 'TAKEAWAY')
        ..addAll({'status': 'PLACED', 'tableId': tableId, 'customerId': u['id'], 'customerName': u['fullName'], 'note': b['note']});
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final pr = _list(p, 'products').where((x) => x['id'] == l['productId'] && x['online'] == true && x['archived'] != true).firstOrNull ??
            (throw _Err(404, 'not_found', 'Product not found'));
        if (pr['available'] != true) throw _Err(422, 'product_unavailable', '${pr['name']} is sold out');
        final qty = l['qty'] as int;
        if (pr['trackStock'] == true && ((pr['stockQty'] as int?) ?? 0) < _reserved(p, pr['id'] as String, id) + qty) {
          throw _Err(422, 'out_of_stock', 'Not enough ${pr['name']} in stock');
        }
        final price = _price(pr, l['options'] as List? ?? []);
        (o['lines'] as List).add({
          'id': _id(s, 'l'), 'productId': pr['id'], 'name': price.label, 'qty': qty, 'unitPrice': price.unit, 'options': price.snapshot,
          'note': l['note'], 'discountBps': 0, 'total': PosPricing.lineTotal(price.unit, qty, 0), 'sentQty': 0, 'refundedQty': 0,
          'station': pr['station'], 'voided': false, 'sort': i,
        });
      }
      _recompute(p, o);
      final intentId = _id(s, 'i');
      (s['intents'] as Map)[intentId] = {
        'id': intentId, 'merchantId': m['id'], 'amount': o['total'], 'note': 'Order #${o['number']}', 'status': 'OPEN',
        'qr': 'swntq://pay/i/$intentId', 'orderId': id, 'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 15)).toIso8601String(),
      };
      o['intentId'] = intentId;
      (p['orders'] as Map)[id] = o;
      _audit(p, null, 'ONLINE_ORDER_PLACED', 'order', id, {'number': o['number'], 'total': o['total']});
      _save(s);
      return _orderView(s, p, o);
    }
    final one = RegExp(r'^/v1/orders/([^/]+)(/cancel)?$').firstMatch(path);
    if (one != null) {
      final found = mine().where((e) => e.$2['id'] == one.group(1)).firstOrNull ?? (throw _Err(404, 'not_found', 'Order not found'));
      final (p, o) = found;
      if (one.group(2) != null && method == 'POST') {
        final m = (s['merchants'] as Map)[o['merchantId']] as Map<String, dynamic>;
        switch (o['status']) {
          case 'PLACED':
            o['status'] = 'CANCELLED';
            _cancelIntents(s, o['id'] as String);
          case 'SUBMITTED':
            _closeWithRefund(s, m, p, o, 'CANCELLED', 'Cancelled by the customer');
          default:
            throw _Err(409, 'order_in_progress', 'The shop has already accepted this order');
        }
        _audit(p, null, 'ONLINE_ORDER_CANCELLED', 'order', o['id'] as String, {'by': 'customer'});
        _save(s);
      }
      return _orderView(s, p, o);
    }
    return _notFound;
  }

  bool _isOpen(Map<String, dynamic> st) {
    if (st['onlineOrdering'] != true) return false;
    final cairo = DateTime.now().toUtc().add(const Duration(hours: 2)); // Cairo; close enough for the demo
    final hours = (st['openingHours'] as Map? ?? {}).cast<String, dynamic>();
    int mins(String hhmm) => int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3, 5));
    final now = cairo.hour * 60 + cairo.minute;
    bool check(int weekday, bool previous) {
      final h = (hours['$weekday'] as List?)?.cast<String>();
      if (h == null || h.length != 2) return false;
      final open = mins(h[0]), close = mins(h[1]);
      final overnight = close <= open;
      if (previous) return overnight && now < close;
      return overnight ? now >= open : now >= open && now < close;
    }

    return check(cairo.weekday, false) || check(cairo.weekday == 1 ? 7 : cairo.weekday - 1, true);
  }

  /// Online orders the shop did not accept in time are expired and refunded (the backend runs this every 30 s).
  void _expireOnline(Map<String, dynamic> s) {
    var changed = false;
    final now = DateTime.now();
    for (final m in (s['merchants'] as Map).values.cast<Map<String, dynamic>>()) {
      final p = _pos(s, m['id'] as String);
      for (final o in (p['orders'] as Map).values.cast<Map<String, dynamic>>()) {
        if (o['status'] == 'SUBMITTED' && o['acceptBy'] != null && DateTime.parse(o['acceptBy'] as String).isBefore(now)) {
          _closeWithRefund(s, m, p, o, 'EXPIRED', 'The shop did not accept in time');
          _audit(p, null, 'ONLINE_ORDER_EXPIRED', 'order', o['id'] as String);
          changed = true;
        }
      }
    }
    if (changed) _save(s);
  }
}
