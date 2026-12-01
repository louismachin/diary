def tr_entry(key, entry) = "<tr><td><a href=\"/#{key}\">#{entry.date} #{entry.time}</a></td></tr>"
def titlecase(str) = str.gsub(/[[:alpha:]]+/, &:capitalize)

def html_page = <<~HTML
    <!DOCTYPE html>
    <html>
        <head><meta charset="utf-8"><title>Diary</title></head>
        <body>
            <h1>Diary</h1>
            <table>#{get_entries.map { |key, entry| tr_entry(key, entry) }.join}</table>
        </body>
    </html>
HTML

def entry_page(key, entry) = <<~HTML
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>#{entry.date} #{entry.time}</title></head>
    <body>
        <p><a href="/">&larr; All entries</a></p>
        <h1>#{entry.date} #{entry.time}</h1>
        <dl>#{entry.headers.except(:date, :time).map { |k, v| 
            "<dt>#{titlecase(k.to_s)}</dt><dd>#{CGI.escapeHTML(v)}</dd>" 
        }.join}</dl>
        <pre>#{CGI.escapeHTML(entry.body.join("\n"))}</pre>
    </body>
    </html>
HTML

def not_found_page = <<~HTML
    <!DOCTYPE html>
    <html><body><h1>Not found</h1><p><a href="/">Back</a></p></body></html>
HTML

def route(path)
    return [200, html_page] if path == '/'
    key = path.delete_prefix('/')
    entries = get_entries
    if (entry = entries[key])
        [200, entry_page(key, entry)]
    else
        [404, not_found_page]
    end
end

$http_thread = Thread.new do
    server = TCPServer.new('0.0.0.0', HTTP_PORT)
    loop do
        client = server.accept
        Thread.new(client) do |c|
            request_line = c.gets or next
            while (line = c.gets) && !line.strip.empty?; end
            method, target = request_line.split(' ')
            path = target.to_s.split('?').first # drop any ?query
            status, body = route(path)
            reason = status == 200 ? 'OK' : 'Not Found'
            c.write "HTTP/1.1 #{status} #{reason}\r\n" \
                    "Content-Type: text/html; charset=utf-8\r\n" \
                    "Content-Length: #{body.bytesize}\r\n" \
                    "Connection: close\r\n\r\n"
            c.write body unless method == 'HEAD'
        rescue => e
            warn "[http] #{e.full_message}"
        ensure
            c.close
        end
    end
end