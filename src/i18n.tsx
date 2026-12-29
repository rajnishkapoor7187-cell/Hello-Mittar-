
export type AppLanguage = 'en' | 'ne';

const LANGUAGE_KEY = 'hello-mittar-language';

export function getSavedLanguage(): AppLanguage | null {
  try {
    const saved = localStorage.getItem(LANGUAGE_KEY);
    return saved === 'en' || saved === 'ne' ? saved : null;
  } catch {
    return null;
  }
}

export function saveLanguage(language: AppLanguage): void {
  try {
    localStorage.setItem(LANGUAGE_KEY, language);
  } catch {
    // Keep the selected language for the current session.
  }
}

export const translations = {
  en: {
    chooseLanguage: 'Choose your language',
    welcome: 'Welcome to HELLO MITTAR',
    nepali: 'नेपाली',
    english: 'English',
    continue: 'Continue',
  },
  ne: {
    chooseLanguage: 'आफ्नो भाषा छान्नुहोस्',
    welcome: 'HELLO MITTAR मा स्वागत छ',
    nepali: 'नेपाली',
    english: 'English',
    continue: 'अगाडि बढ्नुहोस्',
  },
} as const;

export type TranslationKey = keyof typeof translations.en;

export function translate(
  language: AppLanguage,
  key: TranslationKey,
): string {
  return translations[language][key];
}
