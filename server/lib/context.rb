class ConnectionContext
    attr_reader   :client, :action
    attr_accessor :verb, :tail, :body
    
    def initialize(client, body, action = 'ENTRY')
        @client = client
        @body   = body || nil
        @action = action
        @keys   = {}
    end

    def send(body)
        client.puts body
    end

    def halt(body = nil)
        send body unless body.nil?
        throw :close_connection
    end

    def not_verb
        send "ContextError: Verb \"#{verb}\" is not defined."
        halt
    end
    
    def set(key, value)
        @keys[key] = value
    end

    def action=(word)
        halt "Bad action \"#{word}\"." unless DIARY_ACTIONS.include?(word)
        @action = word
    end

    def dump
        file_dir = File.join(__dir__, '..', 'data')
        FileUtils.mkdir_p(file_dir)
        file_path = File.join(file_dir, @keys.dig('id') || timestamp)
        File.open(file_path, 'w') do |f|
            @keys.each { |key, value| f.puts [key, value].join('=') }
            f.puts "\n", @body
        end
    rescue => error
        puts "ConnectionContext::dump\terror=#{error.message}"
    end
private
    def timestamp
        Time.now.to_i.to_s
    end
end