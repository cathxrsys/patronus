#pragma once

#include <QLocale>
#include <QStringList>

namespace localeutils {

inline QString normalizeLanguageCode(const QString& locale) {
  QString normalized = locale.trimmed();
  if (normalized.isEmpty()) {
    return QStringLiteral("en");
  }

  const int underscore = normalized.indexOf(QLatin1Char('_'));
  const int dash = normalized.indexOf(QLatin1Char('-'));
  int separator = -1;
  if (underscore >= 0 && dash >= 0) {
    separator = qMin(underscore, dash);
  } else if (underscore >= 0) {
    separator = underscore;
  } else if (dash >= 0) {
    separator = dash;
  }
  if (separator > 0) {
    normalized = normalized.left(separator);
  }

  normalized = normalized.toLower();

  if (normalized == QStringLiteral("pt")) return QStringLiteral("pt_BR");
  if (normalized == QStringLiteral("ua")) return QStringLiteral("uk");
  if (normalized == QStringLiteral("kz")) return QStringLiteral("kk");
  if (normalized == QStringLiteral("cn")) return QStringLiteral("zh");
  if (normalized == QStringLiteral("by")) return QStringLiteral("be");
  if (normalized == QStringLiteral("ch")) return QStringLiteral("sv");
  if (normalized == QStringLiteral("tj")) return QStringLiteral("tg");

  return normalized;
}

inline QString displayNameForLanguageCode(const QString& locale) {
  const QString normalized = normalizeLanguageCode(locale);

  if (normalized == QStringLiteral("en")) return QStringLiteral("English");
  if (normalized == QStringLiteral("ru")) return QStringLiteral("Русский");
  if (normalized == QStringLiteral("uk")) return QStringLiteral("Українська");
  if (normalized == QStringLiteral("kk")) return QStringLiteral("Қазақша");
  if (normalized == QStringLiteral("pl")) return QStringLiteral("Polski");
  if (normalized == QStringLiteral("fr")) return QStringLiteral("Français");
  if (normalized == QStringLiteral("de")) return QStringLiteral("Deutsch");
  if (normalized == QStringLiteral("it")) return QStringLiteral("Italiano");
  if (normalized == QStringLiteral("es")) return QStringLiteral("Español");
  if (normalized == QStringLiteral("nl")) return QStringLiteral("Nederlands");
  if (normalized == QStringLiteral("zh")) return QStringLiteral("中文");
  if (normalized == QStringLiteral("be")) return QStringLiteral("Беларуская");
  if (normalized == QStringLiteral("fi")) return QStringLiteral("Suomi");
  if (normalized == QStringLiteral("sv")) return QStringLiteral("Svenska");
  if (normalized == QStringLiteral("ro")) return QStringLiteral("Română");
  if (normalized == QStringLiteral("tg")) return QStringLiteral("Тоҷикӣ");
  if (normalized == QStringLiteral("hi")) return QStringLiteral("हिन्दी");
  if (normalized == QStringLiteral("pt_BR")) return QStringLiteral("Português (Brasil)");
  if (normalized == QStringLiteral("id")) return QStringLiteral("Bahasa Indonesia");
  if (normalized == QStringLiteral("bn")) return QStringLiteral("বাংলা");

  return normalized;
}

inline QString flagAssetCodeForLocale(const QString& locale) {
  const QString normalized = normalizeLanguageCode(locale);

  if (normalized == QStringLiteral("uk")) return QStringLiteral("ua");
  if (normalized == QStringLiteral("kk")) return QStringLiteral("kz");
  if (normalized == QStringLiteral("zh")) return QStringLiteral("cn");
  if (normalized == QStringLiteral("be")) return QStringLiteral("by");
  if (normalized == QStringLiteral("sv")) return QStringLiteral("se");
  if (normalized == QStringLiteral("tg")) return QStringLiteral("tj");
  if (normalized == QStringLiteral("hi")) return QStringLiteral("in");
  if (normalized == QStringLiteral("pt_BR")) return QStringLiteral("br");
  if (normalized == QStringLiteral("bn")) return QStringLiteral("bd");

  return normalized;
}

inline QLocale qLocaleForUiLanguage(const QString& locale) {
  const QString normalized = normalizeLanguageCode(locale);

  if (normalized == QStringLiteral("en")) return QLocale(QStringLiteral("en_US"));
  if (normalized == QStringLiteral("ru")) return QLocale(QStringLiteral("ru_RU"));
  if (normalized == QStringLiteral("uk")) return QLocale(QStringLiteral("uk_UA"));
  if (normalized == QStringLiteral("kk")) return QLocale(QStringLiteral("kk_KZ"));
  if (normalized == QStringLiteral("pl")) return QLocale(QStringLiteral("pl_PL"));
  if (normalized == QStringLiteral("fr")) return QLocale(QStringLiteral("fr_FR"));
  if (normalized == QStringLiteral("de")) return QLocale(QStringLiteral("de_DE"));
  if (normalized == QStringLiteral("it")) return QLocale(QStringLiteral("it_IT"));
  if (normalized == QStringLiteral("es")) return QLocale(QStringLiteral("es_ES"));
  if (normalized == QStringLiteral("nl")) return QLocale(QStringLiteral("nl_NL"));
  if (normalized == QStringLiteral("zh")) return QLocale(QStringLiteral("zh_CN"));
  if (normalized == QStringLiteral("be")) return QLocale(QStringLiteral("be_BY"));
  if (normalized == QStringLiteral("fi")) return QLocale(QStringLiteral("fi_FI"));
  if (normalized == QStringLiteral("sv")) return QLocale(QStringLiteral("sv_SE"));
  if (normalized == QStringLiteral("ro")) return QLocale(QStringLiteral("ro_RO"));
  if (normalized == QStringLiteral("tg")) return QLocale(QStringLiteral("tg_TJ"));
  if (normalized == QStringLiteral("hi")) return QLocale(QStringLiteral("hi_IN"));
  if (normalized == QStringLiteral("pt_BR")) return QLocale(QStringLiteral("pt_BR"));
  if (normalized == QStringLiteral("id")) return QLocale(QStringLiteral("id_ID"));
  if (normalized == QStringLiteral("bn")) return QLocale(QStringLiteral("bn_BD"));

  return QLocale::system();
}

inline const QStringList& supportedLocales() {
  static const QStringList locales = {
      QStringLiteral("en"), QStringLiteral("ru"), QStringLiteral("uk"), QStringLiteral("kk"),
      QStringLiteral("pl"), QStringLiteral("fr"), QStringLiteral("de"), QStringLiteral("it"),
      QStringLiteral("es"), QStringLiteral("nl"), QStringLiteral("zh"), QStringLiteral("be"),
      QStringLiteral("fi"), QStringLiteral("sv"), QStringLiteral("ro"), QStringLiteral("tg"),
      QStringLiteral("hi"), QStringLiteral("pt_BR"), QStringLiteral("id"), QStringLiteral("bn")};
  return locales;
}

inline int localeToIndex(const QString& locale) {
  const int index = supportedLocales().indexOf(normalizeLanguageCode(locale));
  return index < 0 ? 0 : index;
}

inline QString localeFromIndex(int index) {
  return supportedLocales().value(index, QStringLiteral("en"));
}

}  // namespace localeutils