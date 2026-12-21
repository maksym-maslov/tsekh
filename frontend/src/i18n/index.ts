import i18n from 'i18next'
import { initReactI18next } from 'react-i18next'

import en from './en.json'
import uk from './uk.json'

export const defaultNS = 'translation'
export const resources = {
  uk: { translation: uk },
  en: { translation: en },
} as const

void i18n.use(initReactI18next).init({
  resources,
  lng: 'uk',
  fallbackLng: 'uk',
  interpolation: { escapeValue: false },
})

document.documentElement.lang = 'uk'

export default i18n
