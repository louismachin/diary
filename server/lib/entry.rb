class Entry
    attr_reader :headers, :body

    def initialize(headers, body)
        @headers = headers # { date: "...", sol: "...", anything: "..." }
        @body = body
    end

    def [](key) = @headers[key.to_s.downcase.to_sym]
    def method_missing(name, *args) = args.empty? ? @headers[name] : super
    def respond_to_missing?(*) = true
end

def parse_entry(lines)
    lines = lines.map(&:chomp)
    split_at = lines.index { |l| l.strip.empty? } || lines.length
    headers = lines[0...split_at].each_with_object({}) do |line, h|
        key, value = line.split('=', 2)
        raise ArgumentError, "Bad header line: #{line.inspect}" if value.nil?
        h[key.strip.downcase.to_sym] = value.strip
    end
    body = (lines[(split_at + 1)..] || [])
    Entry.new(headers, body)
end

def get_entries
    data = {}
    Dir[DATA_DIR + '/*'].map { |file_path| 
        entry = parse_entry(File.readlines(file_path))
        next unless entry.date
        data[File.basename(file_path)] = entry
    }
    return data
end