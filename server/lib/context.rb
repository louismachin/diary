DIARY_ACTIONS = ['write', 'read', 'index']

class ConnectionContext
    attr_reader   :client, :action
    attr_accessor :verb, :tail, :body
    
    def initialize(client, body, action = 'ENTRY')
        @client = client
        @body   = body || nil
        @action = action
        @keys   = {}
    end

    def send(body) = client.puts body

    def halt(body = nil)
        send body unless body.nil?
        self.send("93 93/93")
        throw :close_connection
    end

    def not_verb
        send "ContextError: Verb \"#{verb}\" is not defined."
        halt
    end

    def description = "'#{action}' request."
    
    def set(key, value) = @keys[key] = value

    def action=(word)
        halt "Bad action \"#{word}\"." unless DIARY_ACTIONS.include?(word)
        @action = word
    end

    def index? = (@action == 'index')

    def write? = (@action == 'write')

    def read? = (@action == 'read')

    def dump
        file_path = File.join(DATA_DIR, @keys.dig('id') || timestamp)
        File.open(file_path, 'w') do |f|
            @keys.each { |key, value| f.puts [key, value].join('=') }
            f.puts "\n", @body
        end
    rescue => error
        puts "ConnectionContext::dump\terror=#{error.message}"
    end

    def index
        Dir[DATA_DIR + '/*'].map { |file_path| File.basename(file_path) }.join("\n")
    end

    def read
        id = @keys.dig('ID')
        puts "id=#{id}"
        halt "No set ID." unless id
        File.read(File.join(DATA_DIR, id))
    rescue
        'Read error.'
    end
private
    def timestamp = Time.now.to_i.to_s
end