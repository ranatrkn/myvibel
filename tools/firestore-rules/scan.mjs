// Yerel Firestore kural taraması. Üretim verisi yok; demo proje.
// Çalıştırma: JAVA_HOME bir JDK/JRE 21 olsun, sonra npm test.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  initializeTestEnvironment,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  query,
  setDoc,
  serverTimestamp,
  Timestamp,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

const kok = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const rules = readFileSync(join(kok, 'firestore.rules'), 'utf8');

const emulator = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const [emulatorHost, emulatorPort] = emulator.split(':');

const env = await initializeTestEnvironment({
  projectId: 'demo-myvibel-rules',
  firestore: {
    rules,
    host: emulatorHost,
    port: Number(emulatorPort),
  },
});

const sonuc = [];
const baglam = new Map();

function robotTemel(ustune = {}) {
  return {
    isim: 'Deneme',
    seviye: 8,
    gelisimPuani: 40,
    etkilesimPuani: 30,
    tokluk: 0,
    enerji: 40,
    mutluluk: 50,
    uykuBitisMs: 0,
    uykuBaslangicMs: 0,
    uykuBaslangicEnerji: 0,
    kazanilanSeviyeOdulleri: [2, 3],
    alinanVilSeviyeleri: { 8: true },
    ...ustune,
  };
}

async function kullaniciYaz(uid, ekstra = {}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const veritabani = ctx.firestore();
    const { robot, ...kalan } = ekstra;
    await setDoc(doc(veritabani, 'users', uid), {
      uid,
      puan: 10,
      gonderiSayisi: 0,
      begeniSayisi: 0,
      yorumSayisi: 0,
      kullaniciAdi: 'deneme',
      adSoyad: 'Deneme Kullanici',
      hesapGizli: false,
      aramaSkoru: 0,
      isModerator: false,
      robot: robotTemel(robot ?? {}),
      ...kalan,
    });
  });
}

function db(uid) {
  if (!baglam.has(uid)) {
    baglam.set(
      uid,
      env.authenticatedContext(uid, { email_verified: true }).firestore(),
    );
  }
  return baglam.get(uid);
}

let anonDb;
function dbAnon() {
  if (!anonDb) anonDb = env.unauthenticatedContext().firestore();
  return anonDb;
}

async function dene(ad, beklenen, fn) {
  try {
    await fn();
    sonuc.push({ ad, beklenen, gercek: 'izin', uyusma: beklenen === 'izin' });
  } catch (e) {
    const metin = String(e?.message || e);
    const limit = /1000 expressions/i.test(metin);
    sonuc.push({
      ad,
      beklenen,
      gercek: 'red',
      limit,
      uyusma: beklenen === 'red' && !limit,
      mesaj: metin.replace(/\s+/g, ' ').slice(0, 280),
    });
  }
}

await dene('yumurta-noktali', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { sonToklukPozitifMs: Date.now() - 4 * 24 * 60 * 60 * 1000 },
  });
  const simdi = Date.now();
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.seviye': 1,
      'robot.gelisimPuani': 0,
      'robot.tokluk': 80,
      'robot.enerji': 70,
      'robot.mutluluk': 65,
      'robot.uykuBitisMs': 0,
      'robot.uykuBaslangicMs': 0,
      'robot.uykuBaslangicEnerji': 0,
      'robot.kazanilanSeviyeOdulleri': [],
      'robot.alinanVilSeviyeleri': {},
      'robot.sonToklukPozitifMs': simdi,
      'robot.sonUygulamaMs': simdi,
      'robot.sonEtkilesimMs': simdi,
      'robot.sonToklukTickMs': simdi,
      'robot.sonMutlulukTickMs': simdi,
      'robot.sonEnerjiDususMs': simdi,
      'robot.sonAktiviteMs': simdi,
      'robot.vilHediyeBaslangicSeviyesi': 1,
    }),
  );
});

await dene('senkron-tokluk-dusus', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { tokluk: 40 } });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.tokluk': 20,
      'robot.sonToklukTickMs': Date.now(),
    }),
  );
});

await dene('yemek-15-vil', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 15,
      'robot.tokluk': 20,
      'robot.sonToklukTickMs': Date.now(),
    }),
  );
});

await dene('seviye-hediye-50', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { alinanVilSeviyeleri: {} } });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 80,
      'robot.alinanVilSeviyeleri': { 8: true },
    }),
  );
});

await dene('seviye-hediye-100', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 21, alinanVilSeviyeleri: {} },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 130,
      'robot.alinanVilSeviyeleri': { 21: true },
    }),
  );
});

await dene('uyku-tum-harita', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { enerji: 40, tokluk: 40 } });
  const simdi = Date.now();
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      robot: robotTemel({
        enerji: 40,
        tokluk: 40,
        uykuBaslangicEnerji: 40,
        uykuBaslangicMs: simdi,
        uykuBitisMs: simdi + 3600000,
      }),
    }),
  );
});

await dene('uyku-noktali', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { enerji: 40, tokluk: 40 } });
  const simdi = Date.now();
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.uykuBaslangicEnerji': 40,
      'robot.uykuBaslangicMs': simdi,
      'robot.uykuBitisMs': simdi + 3600000,
    }),
  );
});

await dene('uyandir-tum-harita', 'izin', async () => {
  await env.clearFirestore();
  const simdi = Date.now();
  await kullaniciYaz('alice', {
    robot: {
      enerji: 40,
      tokluk: 40,
      uykuBaslangicEnerji: 20,
      uykuBaslangicMs: simdi - 1000,
      uykuBitisMs: simdi + 3600000,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      robot: robotTemel({
        enerji: 40,
        tokluk: 40,
        mutluluk: 55,
        uykuBaslangicEnerji: 0,
        uykuBaslangicMs: 0,
        uykuBitisMs: 0,
      }),
    }),
  );
});

await dene('uyandir-noktali', 'izin', async () => {
  await env.clearFirestore();
  const simdi = Date.now();
  await kullaniciYaz('alice', {
    robot: {
      enerji: 40,
      tokluk: 40,
      uykuBaslangicEnerji: 20,
      uykuBaslangicMs: simdi - 1000,
      uykuBitisMs: simdi + 3600000,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.uykuBaslangicEnerji': 0,
      'robot.uykuBaslangicMs': 0,
      'robot.uykuBitisMs': 0,
      'robot.mutluluk': 55,
    }),
  );
});

await dene('begeni-puan', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'posts', 'p1'), {
      userId: 'bob',
      begeniSayisi: 0,
      yorumSayisi: 0,
      skor: 0,
      raporNedeniyleGizli: false,
      ownerHesapGizli: false,
      metin: 'deneme',
    });
  });
  const batch = writeBatch(db('alice'));
  const simdi = Timestamp.now();
  batch.set(doc(db('alice'), 'posts', 'p1', 'likes', 'alice'), {
    userId: 'alice',
    createdAt: simdi,
  });
  batch.set(doc(db('alice'), 'users', 'alice', 'likedPosts', 'p1'), {
    postId: 'p1',
    postOwnerId: 'bob',
    puanAlindi: true,
    createdAt: simdi,
  });
  batch.set(doc(db('alice'), 'users', 'alice', 'begeniOdulleri', 'p1'), {
    geriAlindi: false,
    createdAt: simdi,
  });
  batch.update(doc(db('alice'), 'posts', 'p1'), {
    begeniSayisi: 1,
    skor: 3,
  });
  batch.update(doc(db('alice'), 'users', 'alice'), {
    puan: 12,
    begeniSayisi: 1,
    sonBegeniPuanPostId: 'p1',
  });
  await assertSucceeds(batch.commit());
});

await dene('yorum-puan', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'posts', 'p2'), {
      userId: 'bob',
      begeniSayisi: 0,
      yorumSayisi: 0,
      skor: 0,
      raporNedeniyleGizli: false,
      ownerHesapGizli: false,
      metin: 'deneme',
    });
  });
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'posts', 'p2', 'comments', 'c1'), {
    userId: 'alice',
    kullaniciAdi: 'deneme',
    metin: 'güzel',
    sikayetSayisi: 0,
    raporNedeniyleGizli: false,
    createdAt: Timestamp.now(),
  });
  batch.update(doc(db('alice'), 'posts', 'p2'), {
    yorumSayisi: 1,
    skor: 5,
    sonYorumId: 'c1',
  });
  batch.update(doc(db('alice'), 'users', 'alice'), {
    puan: 13,
    yorumSayisi: 1,
    sonYorumPuanPostId: 'p2',
    sonYorumPuanCommentId: 'c1',
  });
  await assertSucceeds(batch.commit());
});

await dene('takip-puan', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'followRewarded', 'bob'), {
    targetUid: 'bob',
    puanVerildi: true,
    createdAt: Timestamp.now(),
  });
  batch.update(doc(db('alice'), 'users', 'alice'), {
    puan: 15,
    sonTakipOdulUid: 'bob',
  });
  await assertSucceeds(batch.commit());
});

await dene('seviye-arti-2-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), { 'robot.seviye': 10 });
});

await dene('baskasinin-robotu-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('bob'), 'users', 'alice'), { 'robot.seviye': 1 });
});

await dene('vil-artis-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 31,
  });
});

await dene('yumurta-seviye-3-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 3, gelisimPuani: 10, alinanVilSeviyeleri: {} },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.seviye': 1,
    'robot.gelisimPuani': 0,
    'robot.tokluk': 80,
    'robot.enerji': 70,
    'robot.mutluluk': 65,
    'robot.kazanilanSeviyeOdulleri': [],
    'robot.alinanVilSeviyeleri': {},
  });
});

await dene('hediye-kacan-50', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 10,
      alinanVilSeviyeleri: {},
      vilHediyeBaslangicSeviyesi: 5,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 80,
      'robot.alinanVilSeviyeleri': { 6: true },
      'robot.vilHediyeSeviyesi': 6,
    }),
  );
});

await dene('hediye-kacan-100', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 25,
      alinanVilSeviyeleri: { 6: true },
      vilHediyeBaslangicSeviyesi: 5,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 130,
      'robot.alinanVilSeviyeleri': { 6: true, 21: true },
      'robot.vilHediyeSeviyesi': 21,
    }),
  );
});

await dene('hediye-ulasilmamis-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { alinanVilSeviyeleri: {} } });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 9: true },
    'robot.vilHediyeSeviyesi': 9,
  });
});

await dene('hediye-ikinci-kez-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 8: true },
  });
});

await dene('hediye-yanlis-miktar-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { alinanVilSeviyeleri: {} } });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 130,
    'robot.alinanVilSeviyeleri': { 8: true },
  });
});

await dene('hediye-kacan-yanlis-miktar-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 10, alinanVilSeviyeleri: {} },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 130,
    'robot.alinanVilSeviyeleri': { 6: true },
    'robot.vilHediyeSeviyesi': 6,
  });
});

await dene('hediye-iki-anahtar-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 10, alinanVilSeviyeleri: {} },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 6: true, 7: true },
    'robot.vilHediyeSeviyesi': 6,
  });
});

await dene('hediye-eski-anahtar-bozma-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 10, alinanVilSeviyeleri: { 6: true } },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 6: false, 7: true },
    'robot.vilHediyeSeviyesi': 7,
  });
});

await dene('hediye-anahtar-uyusmaz-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 10, alinanVilSeviyeleri: {} },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 6: true },
    'robot.vilHediyeSeviyesi': 8,
  });
});

await dene('hediye-baskasi-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { alinanVilSeviyeleri: {} } });
  await updateDoc(doc(db('bob'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 8: true },
  });
});

await dene('yumurta-odul-kalirsa-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.seviye': 1,
    'robot.gelisimPuani': 0,
    'robot.tokluk': 80,
    'robot.enerji': 70,
    'robot.mutluluk': 65,
    'robot.kazanilanSeviyeOdulleri': [],
  });
});

await dene('usernames-create-uid', 'izin', async () => {
  await env.clearFirestore();
  await assertSucceeds(
    setDoc(doc(db('alice'), 'usernames', 'aliceadi'), {
      uid: 'alice',
      kullaniciAdi: 'aliceadi',
      createdAt: Timestamp.now(),
    }),
  );
});

await dene('usernames-ikinci-kisi-red', 'red', async () => {
  await env.clearFirestore();
  await assertSucceeds(
    setDoc(doc(db('alice'), 'usernames', 'ortak'), {
      uid: 'alice',
      kullaniciAdi: 'ortak',
      createdAt: Timestamp.now(),
    }),
  );
  await setDoc(doc(db('bob'), 'usernames', 'ortak'), {
    uid: 'bob',
    kullaniciAdi: 'ortak',
    createdAt: Timestamp.now(),
  });
});

await dene('usernames-email-create-red', 'red', async () => {
  await env.clearFirestore();
  await setDoc(doc(db('alice'), 'usernames', 'mailli'), {
    uid: 'alice',
    kullaniciAdi: 'mailli',
    email: 'a@b.co',
    createdAt: Timestamp.now(),
  });
});

await dene('anon-usernames-get-red', 'red', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'usernames', 'gizliad'), {
      uid: 'alice',
      kullaniciAdi: 'gizliad',
      email: 'gizli@example.com',
    });
  });
  await getDoc(doc(dbAnon(), 'usernames', 'gizliad'));
});

await dene('anon-usernames-list-red', 'red', async () => {
  await env.clearFirestore();
  await getDocs(query(collection(dbAnon(), 'usernames'), limit(40)));
});

await dene('usernames-liste-emailsiz', 'izin', async () => {
  await env.clearFirestore();
  await setDoc(doc(db('alice'), 'usernames', 'listead'), {
    uid: 'alice',
    kullaniciAdi: 'listead',
    createdAt: Timestamp.now(),
  });
  const snap = await getDocs(
    query(collection(db('bob'), 'usernames'), limit(40)),
  );
  for (const belge of snap.docs) {
    if (Object.hasOwn(belge.data(), 'email')) {
      throw new Error('listede email');
    }
  }
  const tek = await getDoc(doc(db('bob'), 'usernames', 'listead'));
  if (!tek.exists() || Object.hasOwn(tek.data(), 'email')) {
    throw new Error('get email veya belge yok');
  }
});

await dene('anon-loginEmail-get-red', 'red', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(
      doc(ctx.firestore(), 'users', 'alice', 'private', 'loginEmail'),
      { email: 'alice@example.com' },
    );
  });
  await getDoc(doc(dbAnon(), 'users', 'alice', 'private', 'loginEmail'));
});

await dene('baska-loginEmail-get-red', 'red', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(
      doc(ctx.firestore(), 'users', 'alice', 'private', 'loginEmail'),
      { email: 'alice@example.com' },
    );
  });
  await getDoc(doc(db('bob'), 'users', 'alice', 'private', 'loginEmail'));
});

await dene('sahip-loginEmail-get-red', 'red', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(
      doc(ctx.firestore(), 'users', 'alice', 'private', 'loginEmail'),
      { email: 'alice@example.com' },
    );
  });
  await getDoc(doc(db('alice'), 'users', 'alice', 'private', 'loginEmail'));
});

await dene('sahip-loginEmail-yaz-red', 'red', async () => {
  await env.clearFirestore();
  await setDoc(doc(db('alice'), 'users', 'alice', 'private', 'loginEmail'), {
    email: 'alice@example.com',
  });
});

await dene('sahip-loginEmail-sil', 'izin', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(
      doc(ctx.firestore(), 'users', 'alice', 'private', 'loginEmail'),
      { email: 'alice@example.com' },
    );
  });
  await assertSucceeds(
    deleteDoc(doc(db('alice'), 'users', 'alice', 'private', 'loginEmail')),
  );
});

await dene('anon-account-get-red', 'red', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'alice', 'private', 'account'), {
      email: 'alice@example.com',
    });
  });
  await getDoc(doc(dbAnon(), 'users', 'alice', 'private', 'account'));
});

await dene('sahip-account-get', 'izin', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'alice', 'private', 'account'), {
      email: 'alice@example.com',
    });
  });
  await assertSucceeds(
    getDoc(doc(db('alice'), 'users', 'alice', 'private', 'account')),
  );
});

await dene('bedava-seviye-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), { 'robot.seviye': 9 });
});

await dene('bedava-tokluk-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), { 'robot.tokluk': 20 });
});

await dene('yemek-seviye-esik', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { gelisimPuani: 170 } });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 15,
      'robot.tokluk': 20,
      'robot.gelisimPuani': 5,
      'robot.seviye': 9,
      'robot.sonToklukTickMs': Date.now(),
    }),
  );
});

await dene('uyku-gelisim-40', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 11, gelisimPuani: 10, uykuBitisMs: Date.now() + 60000 },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.gelisimPuani': 50,
      'robot.uykuBitisMs': 0,
      'robot.uykuBaslangicMs': 0,
    }),
  );
});

await dene('uyku-seviye-esik', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 11,
      gelisimPuani: 420,
      uykuBitisMs: Date.now() + 60000,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.seviye': 12,
      'robot.gelisimPuani': 10,
      'robot.uykuBitisMs': 0,
    }),
  );
});

await dene('sosyal-vil-2', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 32,
    }),
  );
});

await dene('sosyal-vil-ile-seviye-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 32,
    'robot.seviye': 9,
  });
});

await dene('yumurta-gelisim-10', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 1, gelisimPuani: 0, etkilesimPuani: 0, alinanVilSeviyeleri: {} },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.gelisimPuani': 10,
    }),
  );
});

await dene('yumurta-bedava-seviye-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 1, gelisimPuani: 0, etkilesimPuani: 0 },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), { 'robot.seviye': 2 });
});

await dene('isim-renk', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.isim': 'Mavi',
      'robot.renk': 'mavi',
    }),
  );
});

await dene('profil-duzenle', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      adSoyad: 'Yeni Ad',
      kullaniciAdi: 'yeniad',
      kullaniciAdiKucuk: 'yeniad',
      photoUrl: '',
      avatarKey: 'a1',
      hesapGizli: true,
    }),
  );
});

await dene('haftalik-gorev', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { robot: { seviye: 11 } });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      haftalikGorev: {
        hafta: '2026-W49',
        gunTarih: '2026-12-07',
        puan: 40,
        sayac: { yemek: 1 },
        tamamlanan: ['yemek'],
        gunBonusuAlindi: false,
      },
    }),
  );
});

await dene('hafta-kapanis', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { seviye: 11, etkilesimPuani: 30 },
    haftalikGorev: {
      hafta: '2026-W01',
      gunTarih: '2026-01-05',
      puan: 100,
      sayac: { a: 1 },
      tamamlanan: ['a'],
      gunBonusuAlindi: true,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      haftalikGorev: {
        hafta: '2026-W02',
        gunTarih: '2026-01-12',
        puan: 0,
        sayac: {},
        tamamlanan: [],
        gunBonusuAlindi: false,
      },
      sonOdulHafta: '2026-W01',
      'robot.etkilesimPuani': 80,
    }),
  );
});

await dene('reklam-vil', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  const bugun = Math.floor((Date.now() + 10800000) / 86400000);
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 45,
      reklamVil: { gun: bugun, adet: 1 },
    }),
  );
});

await dene('gonderi-sayac', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'posts', 'gp1'), {
    userId: 'alice',
    begeniSayisi: 0,
    yorumSayisi: 0,
    skor: 0,
    sikayetSayisi: 0,
    raporNedeniyleGizli: false,
    ownerHesapGizli: false,
    metin: 'merhaba',
    kullaniciAdi: 'deneme',
  });
  batch.update(doc(db('alice'), 'users', 'alice'), {
    puan: 20,
    gonderiSayisi: 1,
    sonGonderiPuanPostId: 'gp1',
  });
  await assertSucceeds(batch.commit());
});

await dene('begeni-geri-al', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { puan: 12, begeniSayisi: 1 });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const veritabani = ctx.firestore();
    await setDoc(doc(veritabani, 'posts', 'p3'), {
      userId: 'bob',
      begeniSayisi: 1,
      yorumSayisi: 0,
      skor: 3,
      raporNedeniyleGizli: false,
      ownerHesapGizli: false,
      metin: 'deneme',
    });
    await setDoc(doc(veritabani, 'posts', 'p3', 'likes', 'alice'), {
      userId: 'alice',
    });
    await setDoc(doc(veritabani, 'users', 'alice', 'likedPosts', 'p3'), {
      postId: 'p3',
      postOwnerId: 'bob',
    });
  });
  const batch = writeBatch(db('alice'));
  batch.delete(doc(db('alice'), 'posts', 'p3', 'likes', 'alice'));
  batch.delete(doc(db('alice'), 'users', 'alice', 'likedPosts', 'p3'));
  batch.update(doc(db('alice'), 'users', 'alice'), {
    puan: 10,
    begeniSayisi: 0,
    sonBegeniPuanPostId: 'p3',
  });
  await assertSucceeds(batch.commit());
});

await dene('yorum-geri-al', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', { puan: 13, yorumSayisi: 1 });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const veritabani = ctx.firestore();
    await setDoc(doc(veritabani, 'posts', 'py'), {
      userId: 'bob',
      begeniSayisi: 0,
      yorumSayisi: 1,
      skor: 5,
      raporNedeniyleGizli: false,
      ownerHesapGizli: false,
      metin: 'deneme',
    });
    await setDoc(doc(veritabani, 'posts', 'py', 'comments', 'cy'), {
      userId: 'alice',
      metin: 'güzel',
      sikayetSayisi: 0,
      raporNedeniyleGizli: false,
    });
  });
  const batch = writeBatch(db('alice'));
  batch.delete(doc(db('alice'), 'posts', 'py', 'comments', 'cy'));
  batch.update(doc(db('alice'), 'users', 'alice'), {
    puan: 10,
    yorumSayisi: 0,
    sonYorumPuanPostId: 'py',
    sonYorumPuanCommentId: 'cy',
    'robot.etkilesimPuani': 28,
  });
  await assertSucceeds(batch.commit());
});

await dene('arkadas-yemek-hesaplanan', 'izin', async () => {
  await env.clearFirestore();
  const tick = Date.now() - 5400000;
  await kullaniciYaz('alice');
  await kullaniciYaz('bob', {
    robot: { tokluk: 80, sonToklukTickMs: tick, mutluluk: 50 },
  });
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'bob', 'retyBaglari', 'alice'), {
      benimMs: tick,
    });
  });
  const simdi = Date.now();
  const taban = robotTemel({
    tokluk: 70,
    mutluluk: 53,
    sonToklukTickMs: simdi,
    sonToklukPozitifMs: simdi,
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'bob'), { robot: taban }),
  );
});

await dene('arkadas-yemek-veren', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  const taban = robotTemel({
    etkilesimPuani: 10,
    sonArkadasYemek: { bob: Date.now() },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), { robot: taban }),
  );
});

await dene('arkadas-asiri-tokluk-red', 'red', async () => {
  await env.clearFirestore();
  const tick = Date.now() - 5400000;
  await kullaniciYaz('alice');
  await kullaniciYaz('bob', { robot: { tokluk: 80, sonToklukTickMs: tick } });
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'bob', 'retyBaglari', 'alice'), {
      benimMs: tick,
    });
  });
  await updateDoc(doc(db('alice'), 'users', 'bob'), { 'robot.tokluk': 100 });
});

await dene('arkadas-tokluk-dusurme-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await kullaniciYaz('bob', {
    robot: { tokluk: 80, sonToklukTickMs: Date.now() },
  });
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'bob', 'retyBaglari', 'alice'), {
      benimMs: Date.now(),
    });
  });
  await updateDoc(doc(db('alice'), 'users', 'bob'), { 'robot.tokluk': 10 });
});

await dene('robot-kur', 'izin', async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'yeni'), {
      uid: 'yeni',
      puan: 0,
      gonderiSayisi: 0,
      begeniSayisi: 0,
      yorumSayisi: 0,
      kullaniciAdi: 'yeni',
      adSoyad: 'Yeni Kullanici',
      hesapGizli: false,
      aramaSkoru: 0,
    });
  });
  await assertSucceeds(
    updateDoc(doc(db('yeni'), 'users', 'yeni'), {
      robot: { seviye: 1, gelisimPuani: 0, etkilesimPuani: 0 },
    }),
  );
});

await dene('sohbet-olustur-guncelle', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await kullaniciYaz('bob');
  await assertSucceeds(
    setDoc(doc(db('alice'), 'chats', 'alice_bob'), {
      participants: ['alice', 'bob'],
    }),
  );
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'chats', 'alice_bob'), {
      lastMessage: 'selam',
      lastSenderUid: 'alice',
    }),
  );
  await assertSucceeds(
    setDoc(doc(db('alice'), 'chats', 'alice_bob', 'messages', 'm1'), {
      senderUid: 'alice',
      receiverUid: 'bob',
      metin: 'selam',
      mesajTipi: 'text',
    }),
  );
  await assertSucceeds(
    deleteDoc(doc(db('alice'), 'chats', 'alice_bob', 'messages', 'm1')),
  );
});

await dene('katilimci-degistir-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await kullaniciYaz('bob');
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'chats', 'alice_bob'), {
      participants: ['alice', 'bob'],
    });
  });
  await updateDoc(doc(db('alice'), 'chats', 'alice_bob'), {
    participants: ['alice', 'carol'],
  });
});

await dene('baskasinin-mesaji-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await kullaniciYaz('bob');
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'chats', 'alice_bob'), {
      participants: ['alice', 'bob'],
    });
    await setDoc(doc(ctx.firestore(), 'chats', 'alice_bob', 'messages', 'm2'), {
      senderUid: 'bob',
      receiverUid: 'alice',
      metin: 'hey',
    });
  });
  await deleteDoc(doc(db('alice'), 'chats', 'alice_bob', 'messages', 'm2'));
});

await dene('taban-ilk-yaz', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.vilHediyeBaslangicSeviyesi': 8,
    }),
  );
});

await dene('taban-dusurme-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { vilHediyeBaslangicSeviyesi: 8 },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.vilHediyeBaslangicSeviyesi': 5,
  });
});

await dene('taban-seviyeden-buyuk-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.vilHediyeBaslangicSeviyesi': 9,
  });
});

await dene('hediye-taban-esit-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { alinanVilSeviyeleri: {}, vilHediyeBaslangicSeviyesi: 8 },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 8: true },
  });
});

await dene('hediye-taban-alti-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 10,
      alinanVilSeviyeleri: {},
      vilHediyeBaslangicSeviyesi: 8,
    },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.etkilesimPuani': 80,
    'robot.alinanVilSeviyeleri': { 6: true },
    'robot.vilHediyeSeviyesi': 6,
  });
});

await dene('hediye-taban-ustu-guncel', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { alinanVilSeviyeleri: {}, vilHediyeBaslangicSeviyesi: 7 },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 80,
      'robot.alinanVilSeviyeleri': { 8: true },
    }),
  );
});

await dene('yumurta-aclik-yok-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { tokluk: 40, sonToklukPozitifMs: Date.now() },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.seviye': 1,
    'robot.gelisimPuani': 0,
    'robot.tokluk': 80,
    'robot.enerji': 70,
    'robot.mutluluk': 65,
    'robot.uykuBitisMs': 0,
    'robot.uykuBaslangicMs': 0,
    'robot.uykuBaslangicEnerji': 0,
    'robot.kazanilanSeviyeOdulleri': [],
    'robot.alinanVilSeviyeleri': {},
    'robot.vilHediyeBaslangicSeviyesi': 1,
  });
});

await dene('yumurta-sonrasi-hediye', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 8,
      alinanVilSeviyeleri: {},
      vilHediyeBaslangicSeviyesi: 1,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.etkilesimPuani': 80,
      'robot.alinanVilSeviyeleri': { 8: true },
    }),
  );
});

await dene('uyku-odul-listesi', 'izin', async () => {
  await env.clearFirestore();
  const simdi = Date.now();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 11,
      gelisimPuani: 440,
      kazanilanSeviyeOdulleri: [2, 3, 4, 5],
      enerji: 40,
      uykuBitisMs: simdi - 1000,
      uykuBaslangicMs: simdi - 60000,
      uykuBaslangicEnerji: 20,
    },
  });
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.seviye': 12,
      'robot.gelisimPuani': 30,
      'robot.kazanilanSeviyeOdulleri': [2, 3, 4, 5, 7, 10],
      'robot.uykuBitisMs': 0,
      'robot.uykuBaslangicMs': 0,
      'robot.uykuBaslangicEnerji': 0,
      'robot.enerji': 100,
    }),
  );
});

await dene('uyku-odul-listesi-silme-red', 'red', async () => {
  await env.clearFirestore();
  const simdi = Date.now();
  await kullaniciYaz('alice', {
    robot: {
      seviye: 11,
      gelisimPuani: 440,
      kazanilanSeviyeOdulleri: [2, 3, 4, 5],
      enerji: 40,
      uykuBitisMs: simdi - 1000,
      uykuBaslangicMs: simdi - 60000,
      uykuBaslangicEnerji: 20,
    },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.seviye': 12,
    'robot.gelisimPuani': 30,
    'robot.kazanilanSeviyeOdulleri': [2, 3, 4, 7, 10],
    'robot.uykuBitisMs': 0,
    'robot.uykuBaslangicMs': 0,
    'robot.uykuBaslangicEnerji': 0,
    'robot.enerji': 100,
  });
});

await dene('uyku-odul-seviye-uyumsuz-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice', {
    robot: { kazanilanSeviyeOdulleri: [2, 3] },
  });
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.kazanilanSeviyeOdulleri': [2, 3, 4, 5, 7, 10],
  });
});

async function kullaniciTokluksuz(uid) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const robot = robotTemel();
    delete robot.tokluk;
    await setDoc(doc(ctx.firestore(), 'users', uid), {
      uid,
      puan: 10,
      gonderiSayisi: 0,
      begeniSayisi: 0,
      yorumSayisi: 0,
      kullaniciAdi: 'deneme',
      adSoyad: 'Deneme Kullanici',
      hesapGizli: false,
      aramaSkoru: 0,
      isModerator: false,
      robot,
    });
  });
}

await dene('tokluk-ilk-yaz', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciTokluksuz('alice');
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice'), {
      'robot.tokluk': 80,
      'robot.sonToklukTickMs': Date.now(),
    }),
  );
});

await dene('tokluk-ilk-yuz-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciTokluksuz('alice');
  await updateDoc(doc(db('alice'), 'users', 'alice'), {
    'robot.tokluk': 100,
  });
});

function pinOzet(uid, pin) {
  return createHash('sha256')
    .update(`myvibel-ebeveyn:${uid}:${pin}`)
    .digest('hex');
}

function denemeTahmin(pin) {
  return { ozet: pinOzet('alice', pin), zaman: serverTimestamp() };
}

function utcGun() {
  return Math.floor(Date.now() / 86400000);
}

function ebeveynGovde(ustune = {}) {
  return {
    limitDk: 90,
    gun: utcGun(),
    kullanilanDk: 10,
    pinVar: false,
    pinDeneme: 0,
    kilitBitisMs: 0,
    sonOnayMs: 0,
    sema: 2,
    ...ustune,
  };
}

async function ebeveynTohum(uid, ayar, pin) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const veritabani = ctx.firestore();
    await setDoc(doc(veritabani, 'users', uid, 'private', 'ebeveyn'), ayar);
    if (pin) {
      await setDoc(doc(veritabani, 'users', uid, 'private', 'ebeveynPin'), pin);
    }
  });
}

await dene('ebeveyn-olustur', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await assertSucceeds(
    setDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), ebeveynGovde({
      kullanilanDk: 0,
    })),
  );
});

await dene('ebeveyn-limit-acik-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await setDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), ebeveynGovde({
    limitDk: 180,
    kullanilanDk: 0,
  }));
});

await dene('ebeveyn-okuma', 'izin', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde());
  await assertSucceeds(getDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn')));
});

await dene('ebeveyn-baskasi-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde());
  await getDoc(doc(db('bob'), 'users', 'alice', 'private', 'ebeveyn'));
});

await dene('ebeveyn-pin-okuma-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde({ pinVar: true }), {
    pinOzet: pinOzet('alice', '1234'),
    pinDeneme: 0,
    kilitBitisMs: 0,
    onayMs: 0,
  });
  await getDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'));
});

await dene('ebeveyn-dakika', 'izin', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde({ kullanilanDk: 10 }));
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
      kullanilanDk: 11,
    }),
  );
});

await dene('ebeveyn-dakika-dusur-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde({ kullanilanDk: 10 }));
  await updateDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    kullanilanDk: 9,
  });
});

await dene('ebeveyn-limit-pinsiz-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde());
  await updateDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    limitDk: 180,
  });
});

await dene('ebeveyn-yanlis-pin', 'izin', async () => {
  await env.clearFirestore();
  await ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: true, kullanilanDk: 40 }),
    {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 0,
      kilitBitisMs: 0,
      onayMs: 0,
    },
  );
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    pinDeneme: 1,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    pinDeneme: 1,
  });
  await assertSucceeds(batch.commit());
});

await dene('ebeveyn-kilit', 'izin', async () => {
  await env.clearFirestore();
  await ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: true, pinDeneme: 4 }),
    {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 4,
      kilitBitisMs: 0,
      onayMs: 0,
    },
  );
  const batch = writeBatch(db('alice'));
  const kilit = Date.now() + 15 * 60 * 1000;
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    pinDeneme: 5,
    kilitBitisMs: kilit,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    pinDeneme: 5,
    kilitBitisMs: kilit,
  });
  await assertSucceeds(batch.commit());
});

await dene('ebeveyn-kilitte-yanlis-red', 'red', async () => {
  await env.clearFirestore();
  const kilit = Date.now() + 10 * 60 * 1000;
  await ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: true, pinDeneme: 5, kilitBitisMs: kilit }),
    {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 5,
      kilitBitisMs: kilit,
      onayMs: 0,
    },
  );
  const yeniKilit = Date.now() + 15 * 60 * 1000;
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    pinDeneme: 6,
    kilitBitisMs: yeniKilit,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    pinDeneme: 6,
    kilitBitisMs: yeniKilit,
  });
  await batch.commit();
});

await dene('ebeveyn-dogru-pin', 'izin', async () => {
  await env.clearFirestore();
  await ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: true, kullanilanDk: 40 }),
    {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 2,
      kilitBitisMs: 0,
      onayMs: 0,
    },
  );
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('1234'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    onayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 60,
  });
  await assertSucceeds(batch.commit());
});

await dene('ebeveyn-asiri-dusur-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: true, kullanilanDk: 40 }),
    {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 0,
      kilitBitisMs: 0,
      onayMs: 0,
    },
  );
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('1234'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    onayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 9,
  });
  await batch.commit();
});

await dene('ebeveyn-gun-sifir', 'izin', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde({ gun: utcGun() - 1, kullanilanDk: 80 }));
  await assertSucceeds(
    updateDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
      gun: utcGun(),
      kullanilanDk: 1,
    }),
  );
});

await dene('ebeveyn-sil-red', 'red', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await ebeveynTohum('alice', ebeveynGovde());
  await deleteDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'));
});

await dene('ebeveyn-hesapla-sil', 'izin', async () => {
  await env.clearFirestore();
  await kullaniciYaz('alice');
  await ebeveynTohum('alice', ebeveynGovde({ pinVar: true }), {
    pinOzet: pinOzet('alice', '1234'),
    pinDeneme: 0,
    kilitBitisMs: 0,
    onayMs: 0,
  });
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'alice', 'private', 'ebeveynDeneme'), {
      ozet: pinOzet('alice', '1234'),
    });
  });
  const batch = writeBatch(db('alice'));
  batch.delete(doc(db('alice'), 'users', 'alice'));
  batch.delete(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'));
  batch.delete(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'));
  batch.delete(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'));
  await assertSucceeds(batch.commit());
});

function pinliAyar() {
  return {
    ayar: ebeveynGovde({ pinVar: true, kullanilanDk: 40 }),
    pin: {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 0,
      kilitBitisMs: 0,
      onayMs: 0,
    },
  };
}

await dene('ebeveyn-replay-yazmadan-red', 'red', async () => {
  await env.clearFirestore();
  const tohum = pinliAyar();
  await ebeveynTohum('alice', tohum.ayar, tohum.pin);
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'alice', 'private', 'ebeveynDeneme'), {
      ozet: pinOzet('alice', '1234'),
      zaman: Timestamp.fromMillis(1),
    });
  });
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    onayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 180,
  });
  await batch.commit();
});

await dene('ebeveyn-bayat-deneme-red', 'red', async () => {
  await env.clearFirestore();
  const tohum = pinliAyar();
  await ebeveynTohum('alice', tohum.ayar, tohum.pin);
  await assertSucceeds(
    setDoc(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('1234')),
  );
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    onayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 180,
  });
  await batch.commit();
});

await dene('ebeveyn-taze-dogru', 'izin', async () => {
  await env.clearFirestore();
  const tohum = pinliAyar();
  await ebeveynTohum('alice', tohum.ayar, tohum.pin);
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('1234'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    onayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 180,
  });
  await assertSucceeds(batch.commit());
});

await dene('ebeveyn-taze-yanlis', 'izin', async () => {
  await env.clearFirestore();
  const tohum = pinliAyar();
  await ebeveynTohum('alice', tohum.ayar, tohum.pin);
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    pinDeneme: 1,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    pinDeneme: 1,
  });
  await assertSucceeds(batch.commit());
});


await dene('ebeveyn-yanlis-pin-basari-sekli-red', 'red', async () => {
  await env.clearFirestore();
  const tohum = pinliAyar();
  await ebeveynTohum('alice', tohum.ayar, tohum.pin);
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    onayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    pinVar: true,
    limitDk: 180,
    kullanilanDk: 40,
    sema: 2,
  });
  await batch.commit();
});

await dene('ebeveyn-yanlis-pin-pinbelgesi-yok-ayar-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum('alice', ebeveynGovde({ pinVar: true, kullanilanDk: 40 }));
  const simdi = Date.now();
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    limitDk: 180,
  });
  await batch.commit();
});

await dene('ebeveyn-pinvar-false-ama-pin-var-uzerine-yaz-red', 'red', async () => {
  await env.clearFirestore();
  await ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: false }),
    {
      pinOzet: pinOzet('alice', '123456'),
      pinDeneme: 0,
      kilitBitisMs: 0,
      onayMs: 0,
    },
  );
  const batch = writeBatch(db('alice'));
  batch.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin'), {
    pinOzet: pinOzet('alice', '999999'),
    pinDeneme: 0,
    kilitBitisMs: 0,
    onayMs: 0,
  });
  batch.update(doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn'), {
    pinVar: true,
    sema: 2,
    limitDk: 30,
    pinDeneme: 0,
    kilitBitisMs: 0,
  });
  await batch.commit();
});


// ---- PIN'i unuttum: 48 saatlik sıfırlama (sifirlaMs) ----
const SAAT = 60 * 60 * 1000;
function sifirTohum(saatOnce, ekAyar = {}, ekPin = {}) {
  const ist = saatOnce == null ? {} : { sifirlaMs: Timestamp.fromMillis(Date.now() - saatOnce * SAAT) };
  return ebeveynTohum(
    'alice',
    ebeveynGovde({ pinVar: true, kullanilanDk: 40, ...ist, ...ekAyar }),
    {
      pinOzet: pinOzet('alice', '1234'),
      pinDeneme: 0,
      kilitBitisMs: 0,
      onayMs: 0,
      ...ist,
      ...ekPin,
    },
  );
}
const pinRefA = () => doc(db('alice'), 'users', 'alice', 'private', 'ebeveynPin');
const ayarRefA = () => doc(db('alice'), 'users', 'alice', 'private', 'ebeveyn');

function sifirIstekBatch(deger) {
  const b = writeBatch(db('alice'));
  b.update(pinRefA(), { sifirlaMs: deger });
  b.update(ayarRefA(), { sifirlaMs: deger });
  return b;
}

function sifirUygulaBatch({ yeniPin = '999999', ayarEk = {}, pinEk = {} } = {}) {
  const b = writeBatch(db('alice'));
  b.update(pinRefA(), {
    pinOzet: pinOzet('alice', yeniPin),
    pinDeneme: 0,
    kilitBitisMs: 0,
    sifirlaMs: 0,
    ...pinEk,
  });
  b.update(ayarRefA(), {
    pinDeneme: 0,
    kilitBitisMs: 0,
    sifirlaMs: 0,
    sema: 2,
    ...ayarEk,
  });
  return b;
}

await dene('ebeveyn-sifirla-istek-izin', 'izin', async () => {
  await env.clearFirestore();
  await sifirTohum(null);
  await assertSucceeds(sifirIstekBatch(serverTimestamp()).commit());
});

await dene('ebeveyn-sifirla-istek-geriye-tarihli-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(null);
  await sifirIstekBatch(Timestamp.fromMillis(Date.now() - 49 * SAAT)).commit();
});

await dene('ebeveyn-sifirla-istek-sayi-geriye-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(null);
  await sifirIstekBatch(Date.now() - 49 * SAAT).commit();
});

await dene('ebeveyn-sifirla-istek-yeniden-yazma-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  await sifirIstekBatch(serverTimestamp()).commit();
});

await dene('ebeveyn-sifirla-48-oncesi-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(47);
  await sifirUygulaBatch().commit();
});

await dene('ebeveyn-sifirla-istek-yokken-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(null);
  await sifirUygulaBatch().commit();
});

await dene('ebeveyn-sifirla-48-oncesi-yalniz-pin-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  const b = writeBatch(db('alice'));
  b.update(pinRefA(), { pinOzet: pinOzet('alice', '999999') });
  await b.commit();
});

await dene('ebeveyn-sifirla-48-sonrasi-izin', 'izin', async () => {
  await env.clearFirestore();
  await sifirTohum(49);
  await assertSucceeds(sifirUygulaBatch().commit());
});

await dene('ebeveyn-sifirla-48-sonrasi-kilitte-izin', 'izin', async () => {
  await env.clearFirestore();
  const kilit = Date.now() + 10 * 60 * 1000;
  await sifirTohum(49, { pinDeneme: 5, kilitBitisMs: kilit }, { pinDeneme: 5, kilitBitisMs: kilit });
  await assertSucceeds(sifirUygulaBatch().commit());
});

await dene('ebeveyn-sifirla-48-sonrasi-limit-degistirme-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(49);
  await sifirUygulaBatch({ ayarEk: { limitDk: 180 } }).commit();
});

await dene('ebeveyn-sifirla-48-sonrasi-sure-dusurme-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(49);
  await sifirUygulaBatch({ ayarEk: { kullanilanDk: 0 } }).commit();
});

await dene('ebeveyn-sifirla-istegi-yanlis-pin-silmez-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  const b = writeBatch(db('alice'));
  b.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  b.update(pinRefA(), { pinDeneme: 1, sifirlaMs: 0 });
  b.update(ayarRefA(), { pinDeneme: 1, sifirlaMs: 0 });
  await b.commit();
});

await dene('ebeveyn-sifirla-istegi-yanlis-pin-korunur', 'izin', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  const gec = Timestamp.fromMillis(Date.now() - 10 * SAAT);
  const b = writeBatch(db('alice'));
  b.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  b.update(pinRefA(), { pinDeneme: 1 });
  b.update(ayarRefA(), { pinDeneme: 1 });
  await assertSucceeds(b.commit());
  void gec;
});

await dene('ebeveyn-sifirla-istegi-tik-degistiremez-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  await updateDoc(ayarRefA(), { kullanilanDk: 41, sifirlaMs: 0 });
});

await dene('ebeveyn-sifirla-tik-istegi-korur', 'izin', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  await assertSucceeds(updateDoc(ayarRefA(), { kullanilanDk: 41 }));
});

await dene('ebeveyn-sifirla-dogru-pin-iptal', 'izin', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  const simdi = Date.now();
  const b = writeBatch(db('alice'));
  b.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('1234'));
  b.update(pinRefA(), { onayMs: simdi, pinDeneme: 0, kilitBitisMs: 0, sifirlaMs: 0 });
  b.update(ayarRefA(), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 60,
    sifirlaMs: 0,
  });
  await assertSucceeds(b.commit());
});

await dene('ebeveyn-sifirla-48-sonrasi-dogru-pin-iptal', 'izin', async () => {
  await env.clearFirestore();
  await sifirTohum(49);
  const simdi = Date.now();
  const b = writeBatch(db('alice'));
  b.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('1234'));
  b.update(pinRefA(), { onayMs: simdi, pinDeneme: 0, kilitBitisMs: 0, sifirlaMs: 0 });
  b.update(ayarRefA(), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 60,
    sifirlaMs: 0,
  });
  await assertSucceeds(b.commit());
});

await dene('ebeveyn-sifirla-yanlis-pin-istekli-onay-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(10);
  const simdi = Date.now();
  const b = writeBatch(db('alice'));
  b.set(doc(db('alice'), 'users', 'alice', 'private', 'ebeveynDeneme'), denemeTahmin('0000'));
  b.update(pinRefA(), { onayMs: simdi, pinDeneme: 0, kilitBitisMs: 0, sifirlaMs: 0 });
  b.update(ayarRefA(), {
    sonOnayMs: simdi,
    pinDeneme: 0,
    kilitBitisMs: 0,
    kullanilanDk: 10,
    limitDk: 180,
    sifirlaMs: 0,
  });
  await b.commit();
});

await dene('ebeveyn-sifirla-ayna-tek-basina-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(null);
  await updateDoc(ayarRefA(), { sifirlaMs: serverTimestamp() });
});

await dene('ebeveyn-sifirla-ayna-uyusmaz-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(49);
  const b = writeBatch(db('alice'));
  b.update(ayarRefA(), { sifirlaMs: 0, pinDeneme: 0, kilitBitisMs: 0 });
  await b.commit();
});

await dene('ebeveyn-sifirla-pin-istek-tek-basina-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(null);
  await updateDoc(pinRefA(), { sifirlaMs: serverTimestamp() });
});

await dene('ebeveyn-sifirla-48-sonrasi-pin-tek-basina-red', 'red', async () => {
  await env.clearFirestore();
  await sifirTohum(49);
  await updateDoc(pinRefA(), {
    pinOzet: pinOzet('alice', '999999'),
    pinDeneme: 0,
    kilitBitisMs: 0,
    sifirlaMs: 0,
  });
});

await dene('ebeveyn-sifirla-pin-istek-ayna-baska-deger-red', 'red', async () => {
  // Ayna aynı batch'te yazılsa da başka (geriye tarihli) değer alırsa red.
  await env.clearFirestore();
  await sifirTohum(null);
  const b = writeBatch(db('alice'));
  b.update(pinRefA(), { sifirlaMs: serverTimestamp() });
  b.update(ayarRefA(), { sifirlaMs: Timestamp.fromMillis(Date.now() - 49 * SAAT) });
  await b.commit();
});

const hatali = sonuc.filter((s) => !s.uyusma);
const limitli = sonuc.filter((s) => s.limit);
console.log(JSON.stringify({
  toplam: sonuc.length,
  hatali: hatali.length,
  limit: limitli.length,
  sonuc,
}, null, 2));
await env.cleanup();
if (hatali.length > 0 || limitli.length > 0) process.exitCode = 1;
