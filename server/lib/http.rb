def tr_entry(key, entry) = "<tr><td><a href=\"/#{key}\">#{entry.date} #{entry.time}</a></td></tr>"
def titlecase(str) = str.gsub(/[[:alpha:]]+/, &:capitalize)

def html_page = <<~HTML
    <!DOCTYPE html>
    <html>
        <head>
            <link rel="stylesheet" href="/style.css">
            <meta charset="utf-8"><title>Diary</title>
        </head>
        <body>
            <h1>Diary</h1>
            <table>#{get_entries.map { |key, entry| tr_entry(key, entry) }.join}</table>
        </body>
    </html>
HTML

def entry_page(key, entry) = <<~HTML
    <!DOCTYPE html>
    <html>
        <head>
            <link rel="stylesheet" href="/style.css">
            <meta charset="utf-8"><title>#{entry.date} #{entry.time}</title>
        </head>
        <body>
            <p><a href="/">&larr; All entries</a></p>
            <h1>#{entry.date} #{entry.time}</h1>
            <dl>#{entry.headers.except(:date, :time).map { |k, v| 
                "<dt>#{titlecase(k.to_s)}</dt><dd>#{CGI.escapeHTML(v)}</dd>" 
            }.join}</dl>
            <span>#{entry.body.map { |line| CGI.escapeHTML(line) }.join("<br>")}</span>
        </body>
    </html>
HTML

def not_found_page = <<~HTML
    <!DOCTYPE html>
    <html>
        <head>
            <link rel="stylesheet" href="/style.css">
            <meta charset="utf-8"><title>Not found</title>
        </head>
        <body>
            <h1>Not found</h1><p><a href="/">Back</a></p>
        </body>
    </html>
HTML

PAPER_PATH = File.join(__dir__, '..', 'paper.jpg')
CSS_PATH = File.join(__dir__, '..', 'style.css')

def route(path)
    puts "HTTP #{path}"
    return [200, html_page, 'text/html; charset=utf-8'] if path == '/'
    return [200, File.binread(PAPER_PATH), 'image/jpeg'] if path == '/paper.jpg'
    return [200, File.binread(CSS_PATH), 'text/css'] if path == '/style.css'

    key = path.delete_prefix('/')
    entries = get_entries
    if (entry = entries[key])
        [200, entry_page(key, entry), 'text/html; charset=utf-8']
    else
        [404, not_found_page, 'text/html; charset=utf-8']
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
            status, body, content_type = route(path)
            reason = status == 200 ? 'OK' : 'Not Found'
            c.write "HTTP/1.1 #{status} #{reason}\r\n" \
                    "Content-Type: #{content_type}\r\n" \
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