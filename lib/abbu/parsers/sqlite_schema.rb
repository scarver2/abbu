# lib/abbu/parsers/sqlite_schema.rb
# frozen_string_literal: true

module Abbu
  module Parsers
    # Read-only introspection of one Contacts SQLite database: table columns,
    # Core Data entity numbers from Z_PRIMARYKEY, and the group membership join.
    class SqliteSchema
      CONTACT_ENTITY = 'ABCDContact'
      GROUP_ENTITY = 'ABCDGroup'
      LEGACY_GROUP_ENTITY_ID = 15
      LEGACY_MEMBERSHIP = { table: 'Z_ABCDCONTACTGROUP', contact: 'Z_CONTACT', group: 'Z_GROUP' }.freeze

      def initialize(db)
        @db = db
        @columns = {}
      end

      def columns(table)
        @columns[table] ||= @db.table_info(table).map { |column| column['name'] }.freeze
      end

      def table?(table)
        !columns(table).empty?
      end

      def column?(table, column)
        columns(table).include?(column)
      end

      # Contacts 14.0 (2695.500.71) exported this empty table alongside
      # ZABCDCONTACTDATE. Populated components still require a diagnostic.
      def empty_v22_components?
        return @empty_v22_components if defined?(@empty_v22_components)

        expected = %w[Z_PK Z_ENT Z_OPT ZDAY ZERA ZIOSLEGACYIDENTIFIER ZISLEAPMONTH
                      ZMONTH ZYEAR ZCONTACT Z22_CONTACT ZCALENDARIDENTIFIER ZUNIQUEID]
        @empty_v22_components = columns('ZABCDDATECOMPONENTS') == expected &&
                                table?('ZABCDCONTACTDATE') &&
                                @db.get_first_value('SELECT 1 FROM ZABCDDATECOMPONENTS LIMIT 1').nil?
      end

      # Returns the SQL predicate and bind values selecting contact records.
      # Z_PRIMARYKEY names each entity; contacts are ABCDContact and its
      # sub-entities. Databases without that evidence keep the legacy filter.
      def contact_filter
        ids = contact_entity_ids
        return ["Z_ENT != #{LEGACY_GROUP_ENTITY_ID}", []] if ids.empty?

        ["Z_ENT IN (#{(['?'] * ids.length).join(', ')})", ids]
      end

      # Returns { table:, contact:, group: } naming the membership join, or nil.
      def membership
        return LEGACY_MEMBERSHIP if table?(LEGACY_MEMBERSHIP[:table])

        entity_membership
      end

      private

      def contact_entity_ids
        @contact_entity_ids ||= entity_ids_for(CONTACT_ENTITY)
      end

      def entity_ids_for(name)
        root = entities.find { |entity| entity[:name] == name }
        return [] unless root

        ids = [root[:id]]
        frontier = ids
        until frontier.empty?
          frontier = entities.select { |entity| frontier.include?(entity[:super]) }.map { |entity| entity[:id] } - ids
          ids += frontier
        end
        ids.freeze
      end

      def entities
        @entities ||= if %w[Z_ENT Z_NAME Z_SUPER].all? { |column| column?('Z_PRIMARYKEY', column) }
                        @db.execute('SELECT Z_ENT, Z_NAME, Z_SUPER FROM Z_PRIMARYKEY').map do |row|
                          { id: row['Z_ENT'], name: row['Z_NAME'], super: row['Z_SUPER'] }
                        end
                      else
                        []
                      end
      end

      # Core Data names a to-many join after the entity numbers it links, for
      # example Z_22PARENTGROUPS (Z_22CONTACTS, Z_19PARENTGROUPS1).
      def entity_membership
        contact_id = contact_entity_ids.first
        group_id = entity_ids_for(GROUP_ENTITY).first
        return unless contact_id && group_id

        table = "Z_#{contact_id}PARENTGROUPS"
        contact = "Z_#{contact_id}CONTACTS"
        group = columns(table).find { |column| column.match?(/\AZ_#{group_id}PARENTGROUPS\d*\z/) }
        { table: table, contact: contact, group: group }.freeze if group && column?(table, contact)
      end
    end
  end
end
