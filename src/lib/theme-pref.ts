/**
 * تفضيل المظهر: «تلقائي» (يتبع الجهاز، وهو الأصل) أو «نهاري» أو «ليلي».
 *
 * public/boot.js يطبّق التفضيل قبل أول رسم ويتابع تغيّر مظهر الجهاز حين يكون تلقائيا.
 * هذا الملف يقرأ التفضيل ويحفظه من الواجهة، ويعلن تغيّره لمن يهمّه (الغلاف الأصلي
 * عبر themePref في src/native/nativeNav.ts).
 * المفتاح `theme-choice` يحمل light أو dark فقط؛ غيابه يعني «تلقائي».
 */
export type ThemePref = 'auto' | 'light' | 'dark'

export const THEME_PREF_EVENT = 'theme-pref-changed'

export function readThemePref(): ThemePref {
  try {
    const choice = localStorage.getItem('theme-choice')
    if (choice === 'dark' || choice === 'light') return choice
  } catch { /* التخزين المحلي اختياري */ }
  return 'auto'
}

/** مظهر الجهاز يقرؤه boot.js وحده (قاعدة test-day-default)؛ هنا نسأله عنه. */
export function deviceIsDark(): boolean {
  try { return Boolean((window as unknown as { __deviceDark?: () => boolean }).__deviceDark?.()) } catch { return false }
}

/** يحفظ التفضيل ويرجع هل يكون الموقع ليليا بعده. */
export function storeThemePref(pref: ThemePref): boolean {
  try {
    if (pref === 'auto') {
      localStorage.removeItem('theme-choice')
      localStorage.removeItem('theme')
    } else {
      localStorage.setItem('theme-choice', pref)
      /* المفتاح القديم `theme` مرآة للنسخ القديمة المخزّنة. */
      localStorage.setItem('theme', pref)
    }
  } catch { /* noop */ }
  const dark = pref === 'auto' ? deviceIsDark() : pref === 'dark'
  try { window.dispatchEvent(new CustomEvent(THEME_PREF_EVENT, { detail: { pref } })) } catch { /* noop */ }
  return dark
}
