const JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const ALLOWED_MEAL_TYPES = new Set(['sáng', 'trưa', 'tối', 'phụ', 'cả ngày']);
const ALLOWED_FLAGS = new Set([
  'overweight',
  'underweight',
  'highBloodPressure',
  'lowBloodPressure',
  'highGlucose',
  'lowGlucose',
]);

let cachedJwks = null;
let cachedJwksExpireAt = 0;
const memoryDailyCounts = new Map();

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    if (request.method === 'GET' && url.pathname === '/health') {
      return jsonResponse({
        ok: true,
        service: 'suc-khoe-ai-nutrition',
        configured: Boolean(env.GEMINI_API_KEY && env.FIREBASE_PROJECT_ID),
      });
    }

    if (request.method !== 'POST' || url.pathname !== '/v1/meal-suggestions') {
      return jsonResponse({ error: 'not_found' }, 404);
    }

    if (!env.GEMINI_API_KEY) {
      return jsonResponse(
        { error: 'server_not_configured', message: 'Thiếu GEMINI_API_KEY trên Worker.' },
        503,
      );
    }

    const authHeader = request.headers.get('Authorization') || '';
    if (!authHeader.startsWith('Bearer ')) {
      return jsonResponse(
        { error: 'unauthorized', message: 'Cần đăng nhập tài khoản để dùng AI.' },
        401,
      );
    }

    const token = authHeader.slice(7).trim();
    const projectId = (env.FIREBASE_PROJECT_ID || 'suc-khoe-tai-nha').trim();

    let uid;
    try {
      const payload = await verifyFirebaseIdToken(token, projectId);
      uid = payload.sub;
    } catch (err) {
      return jsonResponse(
        { error: 'invalid_token', message: err.message || 'Phiên đăng nhập không hợp lệ.' },
        401,
      );
    }

    const dailyLimit = Math.max(1, parseInt(env.DAILY_LIMIT_PER_USER || '25', 10) || 25);
    const quota = await checkAndConsumeQuota(env, uid, dailyLimit);
    if (!quota.allowed) {
      return jsonResponse(
        {
          error: 'rate_limited',
          message: `Bạn đã dùng hết ${dailyLimit} lượt gợi ý AI hôm nay. Thử lại vào ngày mai nhé.`,
          remaining: 0,
        },
        429,
      );
    }

    let body;
    try {
      const rawText = await request.text();
      if (rawText.length > 8192) {
        return jsonResponse({ error: 'payload_too_large' }, 413);
      }
      body = JSON.parse(rawText);
    } catch {
      return jsonResponse({ error: 'invalid_json' }, 400);
    }

    const sanitized = sanitizePayload(body);
    const primaryModel = (env.GEMINI_PRIMARY_MODEL || 'gemini-3.8-flash').trim();
    const fallbackModel = (env.GEMINI_FALLBACK_MODEL || 'gemini-3.5-flash-lite').trim();
    const modelsToTry =
      fallbackModel && fallbackModel !== primaryModel
        ? [primaryModel, fallbackModel]
        : [primaryModel];

    let lastError = 'AI tạm thời bận, vui lòng thử lại sau.';
    for (const model of modelsToTry) {
      try {
        const result = await callGemini(env.GEMINI_API_KEY, model, sanitized);
        return jsonResponse({
          ...result,
          modelUsed: model,
          remainingQuotaToday: quota.remaining,
        });
      } catch (err) {
        lastError = err.message || lastError;
      }
    }

    return jsonResponse(
      { error: 'upstream_ai_error', message: lastError },
      502,
    );
  },
};

function sanitizePayload(input) {
  const mode = input?.mode === 'chat' ? 'chat' : 'meal';
  const mealType = ALLOWED_MEAL_TYPES.has(input?.mealType) ? input.mealType : 'trưa';
  const goalKcal = clampNum(input?.goalKcal, 800, 5000, 1800);
  const eatenKcal = clampNum(input?.eatenKcal, 0, 8000, 0);
  const remainingKcal = Math.round(goalKcal - eatenKcal);

  const healthFlags = Array.isArray(input?.healthFlags)
    ? input.healthFlags.filter((f) => typeof f === 'string' && ALLOWED_FLAGS.has(f)).slice(0, 6)
    : [];

  const presets = Array.isArray(input?.presets)
    ? input.presets
        .filter((p) => typeof p === 'string' && p.trim().length > 0)
        .map((p) => p.trim().slice(0, 40))
        .slice(0, 6)
    : [];

  const recentMeals = Array.isArray(input?.recentMeals)
    ? input.recentMeals
        .filter((m) => typeof m === 'string' && m.trim().length > 0)
        .map((m) => m.trim().slice(0, 60))
        .slice(0, 8)
    : [];

  const history = Array.isArray(input?.history)
    ? input.history
        .filter((h) => h && typeof h.text === 'string' && h.text.trim().length > 0)
        .slice(-6)
        .map((h) => ({
          role: h.role === 'assistant' ? 'assistant' : 'user',
          text: h.text.trim().slice(0, 300),
        }))
    : [];

  const userPrompt =
    typeof input?.userPrompt === 'string' ? input.userPrompt.trim().slice(0, 300) : '';
  const variationSeed = clampNum(input?.variationSeed, 0, 9999, 0);

  return {
    mode,
    mealType,
    goalKcal: Math.round(goalKcal),
    eatenKcal: Math.round(eatenKcal),
    remainingKcal,
    healthFlags,
    presets,
    recentMeals,
    history,
    userPrompt,
    variationSeed,
  };
}

async function callGemini(apiKey, model, payload) {
  const isChat = payload.mode === 'chat';
  const isFullDay = payload.mealType === 'cả ngày';
  const targetCount = isFullDay ? '4 món chia đủ Sáng, Trưa, Tối và 1 bữa Phụ' : '4-5 món khác nhau';

  const flagDescriptions = {
    highBloodPressure: 'Huyết áp cao: bắt buộc ít muối, hạn chế đồ kho mặn/mắm/đồ hộp/mì gói',
    lowBloodPressure: 'Huyết áp thấp: ưu tiên món ấm, đủ nước và đạm',
    highGlucose: 'Đường huyết cao: ưu tiên GI thấp, giàu chất xơ, tránh đường/đồ ngọt/cơm trắng quá nhiều',
    lowGlucose: 'Đường huyết thấp: cần đủ tinh bột hấp thu ổn định',
    overweight: 'Kiểm soát cân nặng: hạn chế chiên rán nhiều dầu, ưu tiên đạm nạc & rau xanh',
    underweight: 'Cần tăng cân lành mạnh: ưu tiên giàu đạm và năng lượng tốt',
  };

  const healthNotes = payload.healthFlags.length
    ? payload.healthFlags.map((f) => `- ${flagDescriptions[f]}`).join('\n')
    : '- Không có cờ cảnh báo đặc biệt; ăn cân bằng dinh dưỡng.';

  const systemInstruction = [
    'Bạn là trợ lý dinh dưỡng Việt Nam ngắn gọn, thực tế trong ứng dụng Sức Khỏe Tại Nhà.',
    'NGUYÊN TẮC QUAN TRỌNG NHẤT: HỎI GÌ TRẢ LỜI ĐÚNG ĐÓ, đi thẳng vào câu hỏi của người dùng, không lan man.',
    'Quy tắc chế độ chat:',
    '- Nếu người dùng hỏi thông tin/calo/dinh dưỡng của 1 món hay đồ uống (vd "coca bao nhiêu kcal", "1 quả trứng bao nhiêu đạm", "ăn chuối buổi tối được không"), chỉ trả lời trực tiếp, súc tích trong "reply", để "tip": "" và "items": [] — TUYỆT ĐỐI KHÔNG tự gợi ý thêm danh sách món ăn khác.',
    '- CHỈ điền "items" (tối đa 3-4 món Việt thực tế) khi người dùng CHỦ ĐỘNG hỏi gợi ý món ăn, lên thực đơn, "ăn gì", "nấu gì" hoặc "đổi món".',
    '- Chỉ tư vấn đồ ăn/dinh dưỡng thông thường, KHÔNG kê đơn thuốc, thực phẩm chức năng hay chẩn đoán bệnh.',
    '- Trả về DUY NHẤT JSON hợp lệ đúng cấu trúc yêu cầu, không viết markdown hay giải thích ngoài JSON.',
  ].join('\n');

  const historyBlock = payload.history.length
    ? `Lịch sử trò chuyện gần đây:\n${payload.history
        .map((h) => `${h.role === 'assistant' ? 'AI' : 'Người dùng'}: ${h.text}`)
        .join('\n')}`
    : '';

  const userLines = [
    `Ngữ cảnh tham khảo (chỉ dùng khi liên quan tới câu hỏi): Mục tiêu ${payload.goalKcal} kcal | Đã ăn ${payload.eatenKcal} kcal | Còn lại ${payload.remainingKcal} kcal | Khung bữa hiện tại: ${payload.mealType}`,
    `Lưu ý sức khỏe:\n${healthNotes}`,
    payload.presets.length ? `Ưu tiên đã chọn: ${payload.presets.join(', ')}` : '',
    payload.recentMeals.length ? `Món đã ăn 3 ngày qua: ${payload.recentMeals.join(', ')}` : '',
    historyBlock,
    payload.userPrompt
      ? `Tin nhắn của người dùng: "${payload.userPrompt}"`
      : `Người dùng muốn gợi ý thực đơn cho khung bữa "${payload.mealType}".`,
    payload.variationSeed > 0
      ? `Biến thể mới số #${payload.variationSeed}: gợi ý danh sách món mới mẻ khác các món cũ.`
      : '',
    isChat
      ? 'Hãy trả lời trực tiếp câu hỏi trong "reply" (1-4 câu rõ ràng). CHỈ đưa danh sách món vào "items" nếu người dùng thực sự nhờ gợi ý món/thực đơn/ăn gì/nấu gì; còn lại bắt buộc để "items": [] và "tip": "".'
      : `Hãy đề xuất ${targetCount}.`,
    'Trả về JSON chính xác theo mẫu:',
    '{',
    '  "reply": "Câu trả lời trực tiếp, ngắn gọn bằng tiếng Việt",',
    '  "tip": "Mẹo ngắn nếu thật sự cần, không thì để chuỗi rỗng",',
    '  "items": [',
    '    {',
    '      "name": "Tên món ăn ngắn gọn",',
    '      "mealType": "sáng | trưa | tối | phụ",',
    '      "portion": "Khẩu phần cụ thể (vd: 1 tô vừa, 1 đĩa 300g)",',
    '      "kcal": 420,',
    '      "proteinG": 28,',
    '      "carbG": 45,',
    '      "fatG": 12,',
    '      "reason": "1 câu ngắn giải thích vì sao phù hợp",',
    '      "prepNote": ""',
    '    }',
    '  ]',
    '}',
  ]
    .filter(Boolean)
    .join('\n');

  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  const resp = await fetch(endpoint, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-goog-api-key': apiKey,
    },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: systemInstruction }] },
      contents: [{ role: 'user', parts: [{ text: userLines }] }],
      generationConfig: {
        responseMimeType: 'application/json',
        temperature: payload.variationSeed > 0 ? 0.9 : 0.7,
        maxOutputTokens: 1600,
      },
    }),
  });

  if (!resp.ok) {
    const errText = await resp.text().catch(() => '');
    throw new Error(`Gemini ${model} lỗi ${resp.status}: ${errText.slice(0, 160)}`);
  }

  const data = await resp.json();
  const rawText =
    data?.candidates?.[0]?.content?.parts
      ?.map((p) => p?.text || '')
      .join('')
      .trim() || '';

  if (!rawText) {
    throw new Error(`Gemini ${model} trả về nội dung trống.`);
  }

  const parsed = parseJsonDefensively(rawText);
  const items = Array.isArray(parsed?.items) ? parsed.items : [];
  const validItems = items
    .map((item) => normalizeItem(item, isFullDay ? 'trưa' : payload.mealType))
    .filter(Boolean)
    .slice(0, 8);

  const replyText =
    typeof parsed.reply === 'string' && parsed.reply.trim()
      ? parsed.reply.trim().slice(0, 700)
      : typeof parsed.summary === 'string' && parsed.summary.trim()
        ? parsed.summary.trim().slice(0, 400)
        : '';

  if (!isChat && !validItems.length) {
    throw new Error(`Gemini ${model} không trả về món ăn hợp lệ.`);
  }
  if (isChat && !replyText && !validItems.length) {
    throw new Error(`Gemini ${model} không trả về câu trả lời hợp lệ.`);
  }

  const fallbackSummary =
    replyText || 'Thực đơn AI cá nhân hóa theo ngân sách calo và tình trạng sức khỏe của bạn.';

  return {
    reply: fallbackSummary,
    summary:
      typeof parsed.summary === 'string' && parsed.summary.trim()
        ? parsed.summary.trim().slice(0, 260)
        : fallbackSummary.slice(0, 260),
    tip: typeof parsed.tip === 'string' ? parsed.tip.trim().slice(0, 200) : '',
    items: validItems,
  };
}

function normalizeItem(raw, fallbackMealType) {
  if (!raw || typeof raw !== 'object') return null;
  const name = typeof raw.name === 'string' ? raw.name.trim().slice(0, 90) : '';
  const kcal = Number(raw.kcal);
  if (!name || !Number.isFinite(kcal) || kcal < 20 || kcal > 2500) return null;

  const mt = typeof raw.mealType === 'string' ? raw.mealType.trim().toLowerCase() : '';
  const mealType = ['sáng', 'trưa', 'tối', 'phụ'].includes(mt)
    ? mt
    : ['sáng', 'trưa', 'tối', 'phụ'].includes(fallbackMealType)
      ? fallbackMealType
      : 'trưa';

  return {
    name,
    mealType,
    portion: typeof raw.portion === 'string' ? raw.portion.trim().slice(0, 60) : '1 phần',
    kcal: Math.round(kcal),
    proteinG: clampNum(raw.proteinG, 0, 200, 0),
    carbG: clampNum(raw.carbG, 0, 300, 0),
    fatG: clampNum(raw.fatG, 0, 150, 0),
    reason: typeof raw.reason === 'string' ? raw.reason.trim().slice(0, 180) : '',
    prepNote: typeof raw.prepNote === 'string' ? raw.prepNote.trim().slice(0, 120) : '',
  };
}

function parseJsonDefensively(text) {
  let cleaned = text.trim();
  if (cleaned.startsWith('```')) {
    cleaned = cleaned.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '').trim();
  }
  const firstBrace = cleaned.indexOf('{');
  const lastBrace = cleaned.lastIndexOf('}');
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    cleaned = cleaned.slice(firstBrace, lastBrace + 1);
  }
  return JSON.parse(cleaned);
}

async function checkAndConsumeQuota(env, uid, limit) {
  const day = new Date().toISOString().slice(0, 10);
  const key = `ai_q:${day}:${uid}`;

  if (env.RATE_LIMIT_KV) {
    const raw = await env.RATE_LIMIT_KV.get(key);
    const current = parseInt(raw || '0', 10) || 0;
    if (current >= limit) {
      return { allowed: false, remaining: 0 };
    }
    const next = current + 1;
    await env.RATE_LIMIT_KV.put(key, String(next), { expirationTtl: 90000 });
    return { allowed: true, remaining: Math.max(0, limit - next) };
  }

  const current = memoryDailyCounts.get(key) || 0;
  if (current >= limit) {
    return { allowed: false, remaining: 0 };
  }
  const next = current + 1;
  memoryDailyCounts.set(key, next);
  return { allowed: true, remaining: Math.max(0, limit - next) };
}

async function verifyFirebaseIdToken(jwt, projectId) {
  const parts = jwt.split('.');
  if (parts.length !== 3) throw new Error('Token sai định dạng.');

  const header = JSON.parse(decodeBase64UrlToString(parts[0]));
  const payload = JSON.parse(decodeBase64UrlToString(parts[1]));
  if (header.alg !== 'RS256' || !header.kid) {
    throw new Error('Thuật toán token không được hỗ trợ.');
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const expectedIssuer = `https://securetoken.google.com/${projectId}`;
  if (payload.aud !== projectId) throw new Error('Token không thuộc ứng dụng này.');
  if (payload.iss !== expectedIssuer) throw new Error('Issuer token không hợp lệ.');
  if (typeof payload.sub !== 'string' || !payload.sub.trim()) {
    throw new Error('Token thiếu mã người dùng.');
  }
  if (typeof payload.exp !== 'number' || payload.exp <= nowSec) {
    throw new Error('Phiên đăng nhập đã hết hạn.');
  }
  if (typeof payload.iat !== 'number' || payload.iat > nowSec + 300) {
    throw new Error('Thời gian cấp token không hợp lệ.');
  }

  const jwk = await getGoogleJwk(header.kid);
  if (!jwk) throw new Error('Không tìm thấy khóa xác thực phù hợp.');

  const cryptoKey = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );

  const signingInput = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const signature = decodeBase64UrlToBytes(parts[2]);
  const valid = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', cryptoKey, signature, signingInput);
  if (!valid) throw new Error('Chữ ký token không hợp lệ.');

  return payload;
}

async function getGoogleJwk(kid) {
  const now = Date.now();
  if (!cachedJwks || now >= cachedJwksExpireAt) {
    const resp = await fetch(JWKS_URL);
    if (!resp.ok) throw new Error('Không tải được khóa xác thực Google.');
    const cc = resp.headers.get('cache-control') || '';
    const m = /max-age=(\d+)/i.exec(cc);
    const maxAgeSec = m ? parseInt(m[1], 10) : 3600;
    const data = await resp.json();
    cachedJwks = Array.isArray(data?.keys) ? data.keys : [];
    cachedJwksExpireAt = now + Math.max(300, maxAgeSec) * 1000;
  }
  return cachedJwks.find((k) => k.kid === kid) || null;
}

function decodeBase64UrlToBytes(str) {
  const padded = str.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((str.length + 3) % 4);
  const bin = atob(padded);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeBase64UrlToString(str) {
  return new TextDecoder().decode(decodeBase64UrlToBytes(str));
}

function clampNum(v, min, max, fallback) {
  const n = Number(v);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  };
}

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...corsHeaders(),
    },
  });
}
