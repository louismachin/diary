def parse_entry(lines)
    lines = lines.map(&:chomp)
    split_at = lines.index { |l| l.strip.empty? } || lines.length
    headers = lines[0...split_at].each_with_object({}) do |line, h|
        key, value = line.split('=', 2)
        raise ArgumentError, "Bad header line: #{line.inspect}" if value.nil?
        h[key.strip.downcase.to_sym] = value.strip
    end
    body = (lines[(split_at + 1)..] || [])
    Struct.new(*headers.keys, :body, keyword_init: true).new(**headers, body: body)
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