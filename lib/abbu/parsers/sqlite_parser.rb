# lib/abbu/parsers/sqlite_parser.rb
# frozen_string_literal: true

require 'sqlite3'
require_relative '../contact'
require_relative '../diagnostic'
require_relative '../parse_error'
require_relative '../utils/label_normalizer'
require_relative '../utils/source_descriptor'
require_relative 'sqlite_schema'

module Abbu
  module Parsers
    class SqliteParser # rubocop:disable Metrics/ClassLength
      APPLE_EPOCH_OFFSET = 978_307_200
      # ZBIRTHDAYYEAR and ZDATEYEAR hold this placeholder when a date has no year.
      YEARLESS_YEAR = 1604

      # Column-name → attr_accessor mapping for flat fields on ZABCDRECORD
      RECORD_FIELD_MAP = {
        'ZFIRSTNAME' => :first_name, 'ZMIDDLENAME' => :middle_name,
        'ZLASTNAME' => :last_name,
        'ZNICKNAME' => :nickname, 'ZTITLE' => :prefix,
        'ZSUFFIX' => :suffix, 'ZORGANIZATION' => :company,
        'ZJOBTITLE' => :job_title, 'ZDEPARTMENT' => :department,
        'ZMAIDENNAME' => :maiden_name,
        'ZPHONETICFIRSTNAME' => :phonetic_first_name,
        'ZPHONETICMIDDLENAME' => :phonetic_middle_name,
        'ZPHONETICLASTNAME' => :phonetic_last_name,
        'ZPHONETICORGANIZATION' => :phonetic_company,
        'ZPRONOUNS' => :pronouns,
        'ZRINGTONE' => :ringtone, 'ZTEXTTONE' => :texttone,
        'ZVERIFICATIONCODE' => :verification_code,
        'ZIMAGEURI' => :image_uri
      }.freeze

      attr_reader :diagnostics

      def initialize(db_paths, root_path: nil, readonly: true, diagnostics: nil, strict: false)
        @db_paths = Array(db_paths)
        @readonly = readonly
        @root_path = root_path
        @diagnostics = diagnostics || []
        @missing_optional_data = {}
        @schemas = {}
        @strict = strict
      end

      def contacts
        @db_paths.flat_map do |db_path|
          parse_db(db_path)
        end
      end

      def each_contact(&block)
        return enum_for(:each_contact) unless block

        @db_paths.each do |path|
          stream_db(path, &block)
        end
      end

      private

      def stream_db(path)
        @active_db_path = path
        db = SQLite3::Database.new(path.to_s, readonly: true)
        db.results_as_hash = true
        predicate, binds = schema(db).contact_filter
        statement = stream_statement(db, predicate)
        statement.execute(*binds).each { |row| yield build_contact(db, row, path) }
      ensure
        statement&.close
        db&.close
      end

      def stream_statement(db, predicate)
        db.prepare("SELECT * FROM ZABCDRECORD WHERE #{predicate}")
      rescue SQLite3::Exception
        fail_required_schema(@active_db_path)
      end

      def parse_db(db_path)
        @active_db_path = db_path
        db = SQLite3::Database.new(db_path.to_s, readonly: @readonly)
        db.results_as_hash = true
        records(db).filter_map { |row| build_contact(db, row, db_path) }
      ensure
        db&.close
      end

      def records(db)
        predicate, binds = schema(db).contact_filter
        db.execute("SELECT * FROM ZABCDRECORD WHERE #{predicate}", binds)
      rescue SQLite3::Exception
        fail_required_schema(@active_db_path)
      end

      def emails_for(db, record_id)
        optional_rows(db, record_id, 'ZABCDEMAILADDRESS', 'ZOWNER', %w[ZADDRESSNORMALIZED ZLABEL]).map do |row|
          { address: row['ZADDRESSNORMALIZED'], **label_fields(row['ZLABEL']) }
        end
      end

      def phones_for(db, record_id)
        optional_rows(db, record_id, 'ZABCDPHONENUMBER', 'ZOWNER', %w[ZFULLNUMBER ZLABEL]).map do |row|
          { number: row['ZFULLNUMBER'], **label_fields(row['ZLABEL']) }
        end
      end

      def addresses_for(db, record_id) # rubocop:disable Metrics/MethodLength
        columns = %w[ZSTREET ZCITY ZSTATE ZZIPCODE ZCOUNTRYNAME ZLABEL]
        optional_rows(db, record_id, 'ZABCDPOSTALADDRESS', 'ZOWNER', columns).map do |row|
          {
            street: row['ZSTREET'],
            city: row['ZCITY'],
            state: row['ZSTATE'],
            zip: row['ZZIPCODE'],
            country: row['ZCOUNTRYNAME'],
            **label_fields(row['ZLABEL'])
          }
        end
      end

      def schema(db)
        @schemas[@active_db_path.to_s] ||= SqliteSchema.new(db)
      end

      def groups_for(db, record_id)
        join = schema(db).membership
        return missing_optional_data(SqliteSchema::LEGACY_MEMBERSHIP[:table]) unless join

        query = "SELECT g.Z_PK, #{group_name_expression(db)} AS NAME FROM #{join[:table]} j " \
                "JOIN ZABCDRECORD g ON j.#{join[:group]} = g.Z_PK WHERE j.#{join[:contact]} = ?"
        db.execute(query, record_id).map { |row| { record_id: row['Z_PK'], name: row['NAME'] } }
      end

      # Legacy fixtures name groups in ZFIRSTNAME; observed v22 group records use ZNAME.
      def group_name_expression(db)
        names = %w[ZNAME ZFIRSTNAME].select { |column| schema(db).column?('ZABCDRECORD', column) }
        return 'NULL' if names.empty?

        names.length == 1 ? "g.#{names.first}" : "COALESCE(#{names.map { |name| "g.#{name}" }.join(', ')})"
      end

      def urls_for(db, record_id)
        optional_rows(db, record_id, 'ZABCDURLADDRESS', 'ZOWNER', %w[ZURL ZLABEL]).map do |row|
          { url: row['ZURL'], **label_fields(row['ZLABEL']) }
        end
      end

      def notes_for(db, record_id)
        optional_rows(db, record_id, 'ZABCDNOTE', 'ZCONTACT', %w[ZTEXT]).filter_map { |row| row['ZTEXT'] }
      end

      def related_names_for(db, record_id)
        optional_rows(db, record_id, 'ZABCDRELATEDNAME', 'ZOWNER', %w[ZNAME ZLABEL]).map do |row|
          { name: row['ZNAME'], **label_fields(row['ZLABEL']) }
        end
      end

      def social_profiles_for(db, record_id)
        optional_rows(db, record_id, 'ZABCDSOCIALPROFILE', 'ZOWNER', %w[ZSERVICENAME ZUSERNAME]).map do |row|
          { service: row['ZSERVICENAME'], username: row['ZUSERNAME'] }
        end
      end

      def dates_for(db, record_id)
        return [] if schema(db).empty_v22_components?

        columns = %w[ZYEAR ZMONTH ZDAY ZLABEL]
        optional_rows(db, record_id, 'ZABCDDATECOMPONENTS', 'ZOWNER', columns).map { |row| date_from(row) }
      end

      # Observed v22 stores keep labelled dates (for example anniversaries) in
      # ZABCDCONTACTDATE as Apple absolute time at noon UTC. Older layouts have
      # no such table, so its absence is not a diagnostic.
      def contact_dates_for(db, record_id)
        return [] unless schema(db).table?('ZABCDCONTACTDATE')

        columns = %w[ZDATE ZDATEYEAR ZLABEL]
        optional_rows(db, record_id, 'ZABCDCONTACTDATE', 'ZOWNER', columns).filter_map do |row|
          apple_date(row['ZDATE'], row['ZDATEYEAR'], **label_fields(row['ZLABEL']))
        end
      end

      # Older stores name the messaging service ZSERVICENAME; observed v22 stores use ZSERVICE.
      def instant_messages_for(db, record_id)
        columns = ['ZADDRESS', 'ZLABEL', %w[ZSERVICENAME ZSERVICE]]
        optional_rows(db, record_id, 'ZABCDMESSAGINGADDRESS', 'ZOWNER', columns).map do |row|
          { address: row['ZADDRESS'], service: row['ZSERVICENAME'], **label_fields(row['ZLABEL']) }
        end
      end

      # Each column is a name or a list of accepted spellings; rows are keyed by
      # the first spelling. An absent table or columns yield one diagnostic each.
      def optional_rows(db, record_id, table, owner, columns)
        return missing_optional_data(table) unless schema(db).table?(table)

        selected = columns.map { |names| select_column(db, table, Array(names)) }
        missing = missing_columns(db, table, owner, columns, selected)
        return missing_optional_data(table, missing) unless missing.empty?

        db.execute("SELECT #{selected.join(', ')} FROM #{table} WHERE #{owner} = ?", record_id)
      end

      def select_column(db, table, names)
        found = names.find { |name| schema(db).column?(table, name) }
        return unless found

        found == names.first ? found : "#{found} AS #{names.first}"
      end

      def missing_columns(db, table, owner, columns, selected)
        missing = columns.zip(selected).filter_map { |names, found| Array(names).first unless found }
        schema(db).column?(table, owner) ? missing : [owner, *missing]
      end

      def missing_optional_data(table, columns = nil)
        key = [@active_db_path.to_s, table]
        return [] if @missing_optional_data[key]

        @missing_optional_data[key] = true
        recover(optional_diagnostic(table, columns), fallback: [])
      end

      def optional_diagnostic(table, columns)
        Diagnostic.new(
          category: :missing_optional_data,
          message: columns ? 'Optional SQLite columns are unavailable' : 'Optional SQLite table is unavailable',
          parser: :sqlite,
          source: @active_db_path,
          context: (columns ? { table: table, columns: columns.freeze } : { table: table }).freeze
        )
      end

      def fail_required_schema(db_path)
        diagnostic = Diagnostic.new(
          category: :required_schema,
          message: 'Required SQLite contact schema is unavailable',
          parser: :sqlite,
          source: db_path,
          context: { table: 'ZABCDRECORD' }.freeze
        )
        diagnostics << diagnostic
        raise ParseError, diagnostic
      end

      def build_contact(db, row, db_path)
        contact = Contact.new
        assign_flat_fields(contact, row)
        assign_relational_fields(contact, db, row['Z_PK'])
        contact.birthday ||= record_birthday(row)
        assign_metadata(contact, row, db_path)
        contact
      end

      def recover(diagnostic, fallback:)
        diagnostics << diagnostic
        raise ParseError, diagnostic if @strict

        fallback
      end

      def assign_metadata(contact, row, db_path)
        contact.created_at = apple_time(row['ZCREATIONDATE'])
        contact.modified_at = apple_time(row['ZMODIFICATIONDATE'])
        contact.source = Utils::SourceDescriptor.new(db_path, root_path: @root_path).to_h
      end

      def apple_time(value)
        return if value.nil?

        Time.at(Float(value) + APPLE_EPOCH_OFFSET).utc
      rescue ArgumentError, RangeError, TypeError
        nil
      end

      # Observed v22 stores keep the birthday on the record as Apple absolute
      # time at noon UTC, with ZBIRTHDAYYEAR 1604 marking a yearless birthday.
      def record_birthday(row)
        apple_date(row['ZBIRTHDAY'], row['ZBIRTHDAYYEAR'], label: 'Birthday', raw_label: nil)
      end

      # Reads the UTC calendar day of a noon-UTC Apple timestamp; a separate
      # year column of 1604 marks a date without a year.
      def apple_date(seconds, year_value, label:, raw_label:)
        time = apple_time(seconds)
        return unless time

        year = year_value || time.year
        { year: (year unless year == YEARLESS_YEAR), month: time.month, day: time.day,
          label: label, raw_label: raw_label }
      end

      def label_fields(raw_label)
        { label: Utils::LabelNormalizer.normalize(raw_label), raw_label: raw_label }
      end

      def date_from(row)
        {
          year: row['ZYEAR'], month: row['ZMONTH'], day: row['ZDAY'],
          **label_fields(row['ZLABEL'])
        }
      end

      def assign_flat_fields(contact, row)
        RECORD_FIELD_MAP.each do |column, attr|
          contact.public_send(:"#{attr}=", row[column])
        end
      end

      def assign_relational_fields(contact, db, record_id) # rubocop:disable Metrics/AbcSize,Metrics/MethodLength
        contact.emails           = emails_for(db, record_id)
        contact.phones           = phones_for(db, record_id)
        contact.addresses        = addresses_for(db, record_id)
        contact.group_memberships = groups_for(db, record_id)
        contact.groups           = contact.group_memberships.map { |membership| membership[:name] }
        contact.urls             = urls_for(db, record_id)
        contact.notes            = notes_for(db, record_id)
        contact.related_names    = related_names_for(db, record_id)
        contact.social_profiles  = social_profiles_for(db, record_id)
        contact.instant_messages = instant_messages_for(db, record_id)

        all_dates = dates_for(db, record_id) + contact_dates_for(db, record_id)
        contact.dates = all_dates
        contact.birthday    = all_dates.find { |d| d[:label] == 'Birthday' }
        contact.anniversary = all_dates.find { |d| d[:label] == 'Anniversary' }
        contact.lunar_birthday = all_dates.find { |d| d[:label] == 'LunarBirthday' }
      end
    end
  end
end
