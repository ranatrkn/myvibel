/**
 * Eski kullanıcı adı girişinin bıraktığı e-postaları siler.
 * - usernames/* belgelerinden `email` alanını kaldırır
 * - users/{uid}/private/loginEmail belgelerini siler
 * private/account dokunulmaz. Kimlik dosyası aranmaz, repoya konmaz.
 *
 * Sıra:
 * 1. Yeni Firestore kuralları yayınlanır (istemci artık e-posta yazamaz).
 * 2. Yeni uygulama yayınlanır (giriş yalnız e-posta; eski sürüm kayıt
 *    işlemi loginEmail yazmaya çalıştığı için yeni kuralla tamamlanamaz).
 * 3. Bu betik önce dry-run, sayı doğruysa --apply.
 *
 * Emülatör (sahte veri):
 *   firebase emulators:exec --only firestore --project demo-myvibel-rules ^
 *     --config ../../firebase.json "node dene.mjs"
 *
 * Üretim bu korumayı aşmadan çalışmaz. Rana, kurallar ve uygulama
 * yayında olduktan sonra kendi kimliğiyle:
 *   node eposta-temizle.mjs --emulator-disi
 *   node eposta-temizle.mjs --emulator-disi --apply
 * --emulator-disi servis hesabı dosyası okumaz; kimlik ortamdan gelir.
 * FIRESTORE_EMULATOR_HOST doluysa üretim bayrağı yok sayılır.
 */
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';

const uygula = process.argv.includes('--apply');
const uretimIstegi = process.argv.includes('--emulator-disi');
const emulator = process.env.FIRESTORE_EMULATOR_HOST || '';

if (!emulator && !uretimIstegi) {
  console.error(
    'FIRESTORE_EMULATOR_HOST yok. Üretim için --emulator-disi gerekir. Çıkılıyor.',
  );
  process.exit(1);
}

if (emulator && uretimIstegi) {
  console.error('Emülatör adresi var. --emulator-disi yok sayıldı.');
}

const proje = emulator
  ? process.env.GCLOUD_PROJECT || 'demo-myvibel-rules'
  : process.env.GCLOUD_PROJECT || 'myvibel-app';

initializeApp({ projectId: proje });
const db = getFirestore();

async function sayfalar(kaynak, islem) {
  let son = null;
  for (;;) {
    let sorgu = kaynak.orderBy('__name__').limit(300);
    if (son) sorgu = sorgu.startAfter(son);
    const snap = await sorgu.get();
    if (snap.empty) break;
    for (const belge of snap.docs) await islem(belge);
    son = snap.docs[snap.docs.length - 1];
    if (snap.size < 300) break;
  }
}

let usernameEmail = 0;
let loginEmail = 0;

await sayfalar(db.collection('usernames'), async (belge) => {
  if (!Object.hasOwn(belge.data(), 'email')) return;
  usernameEmail += 1;
  if (uygula) {
    await belge.ref.update({ email: FieldValue.delete() });
  }
});

// Üst users belgesi silinmiş olsa da private/loginEmail kalabilir.
await sayfalar(db.collectionGroup('private'), async (belge) => {
  if (belge.id !== 'loginEmail') return;
  loginEmail += 1;
  if (uygula) await belge.ref.delete();
});

console.log(
  JSON.stringify(
    {
      mod: uygula ? 'apply' : 'dry-run',
      hedef: emulator ? 'emulator' : 'uretim',
      proje,
      usernameEmail,
      loginEmail,
    },
    null,
    2,
  ),
);
