# frozen_string_literal: true

# The order each language writes a date in, from Unicode CLDR 48, for numbers (04/03/2026) and
# for long dates (April 3, 2026). Only what differs from day first is listed: whole languages,
# then the countries that differ from their language. Year-day-month is not listed, since its
# numbers read like year-month-day, so those few languages are written day first.
module LocaleDateOrder
  # The scripts that write a language's dates in another order than its usual script.
  SCRIPTS = {
    'ff-Adlm' => { numeric: 'dmy', long: 'dmy' },
    'ks-Deva' => { numeric: 'mdy', long: 'dmy' },
    'sd-Deva' => { numeric: 'mdy', long: 'mdy' },
    'uz-Arab' => { numeric: 'ymd', long: 'ymd' }
  }.freeze

  NUMERIC = {
    languages: {
      'mdy' => %w[blo ceb chr ee en fil ks om or ti tl xh],
      'ymd' => %w[
        af ak bgc bho bo bua ce ckb csw cv dz eo eu fa ff gaa gv ha hu ii ja jgo kab khq kl ko ksh
        kw lij lkt lmo lrc lt mfe mg mgo mn mzn nds ne nqo nso oc pms prg ps raj rw sah sat sd se
        seh ses sg shi shn si sn st sv szl tn tok tyv ug vmw wae yue za zgh zh zu
      ]
    }.freeze,
    regions: {
      'mdy' => %w[es-PA es-PR fa-AF sd-IN],
      'dmy' => %w[
        en-001 en-150 en-AE en-AG en-AI en-AT en-AU en-BB en-BE en-BM en-BS en-BW en-BZ en-CC en-CH
        en-CK en-CM en-CX en-CY en-CZ en-DD en-DE en-DG en-DK en-DM en-EE en-ER en-ES en-FI en-FJ
        en-FK en-FM en-FR en-FX en-GB en-GD en-GE en-GG en-GH en-GI en-GM en-GS en-GY en-HK en-HU
        en-ID en-IE en-IL en-IM en-IN en-IO en-IT en-JE en-JM en-KE en-KI en-KN en-KY en-LC en-LR
        en-LS en-LT en-LV en-MG en-MO en-MS en-MT en-MU en-MV en-MW en-MY en-NA en-NF en-NG en-NH
        en-NL en-NO en-NR en-NU en-NZ en-PG en-PK en-PL en-PN en-PT en-PW en-RH en-RO en-RW en-SB
        en-SC en-SD en-SG en-SH en-SI en-SK en-SL en-SS en-SX en-SZ en-TC en-TK en-TO en-TT en-TV
        en-TZ en-UA en-UG en-UK en-VC en-VG en-VU en-WS en-ZM en-ZW se-FI sv-FI zh-HK zh-MO
      ],
      'ymd' => %w[en-CA en-JP en-SE en-ZA fr-CA ku-IQ uz-AF]
    }.freeze
  }.freeze

  LONG = {
    languages: {
      'mdy' => %w[ceb chr ee en fil kn ks lkt mni om or smn so ti tl xh zu],
      'ymd' => %w[
        bgc bho blo bo bua ce csw cv dz eo eu gaa gv hu ii ja jgo kl ko kw lij lmo lrc lt mgo ml mn
        my mzn nds ne nqo nso oc pms prg ps raj rw sah sd se shn si sn st szl tn tok tyv vmw yue za
        zh
      ]
    }.freeze,
    regions: {
      'mdy' => %w[sd-IN],
      'dmy' => %w[
        en-001 en-150 en-AE en-AG en-AI en-AT en-AU en-BB en-BE en-BM en-BS en-BW en-BZ en-CC en-CH
        en-CK en-CM en-CX en-CY en-CZ en-DD en-DE en-DG en-DK en-DM en-EE en-ER en-ES en-FI en-FJ
        en-FK en-FM en-FR en-FX en-GB en-GD en-GE en-GG en-GH en-GI en-GM en-GS en-GY en-HK en-HU
        en-ID en-IE en-IL en-IM en-IN en-IO en-IT en-JE en-JM en-KE en-KI en-KN en-KY en-LC en-LR
        en-LS en-LT en-LV en-MG en-MO en-MS en-MT en-MU en-MV en-MW en-MY en-NA en-NF en-NG en-NH
        en-NL en-NO en-NR en-NU en-NZ en-PG en-PK en-PL en-PN en-PT en-PW en-RH en-RO en-RW en-SB
        en-SC en-SD en-SE en-SG en-SH en-SI en-SK en-SL en-SS en-SX en-SZ en-TC en-TK en-TO en-TT
        en-TV en-TZ en-UA en-UG en-UK en-VC en-VG en-VU en-WS en-ZA en-ZM en-ZW se-FI
      ],
      'ymd' => %w[ku-IQ uz-AF]
    }.freeze
  }.freeze

  def self.numeric(language, script, region, full_tag: nil)
    order = SCRIPTS.dig("#{language}-#{script}", :numeric) || find(NUMERIC, language, region)
    full_tag.to_s.downcase.include?('u-ca-iso8601') ? 'ymd' : order
  end

  def self.long(language, script, region)
    SCRIPTS.dig("#{language}-#{script}", :long) || find(LONG, language, region)
  end

  def self.find(table, language, region)
    listed(table[:regions], "#{language}-#{region}") ||
      listed(table[:languages], language) ||
      'dmy'
  end

  def self.listed(lists, key)
    lists.find { |_order, keys| keys.include?(key) }&.first
  end
  private_class_method :find, :listed
end
