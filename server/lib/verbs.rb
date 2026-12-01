define :'93' do
    self.action = tail.first.downcase
end

define :'93_93/93' do
    send index if self.index?
    send read if self.read?
    dump if self.write?
    halt
end

define :set do
    regex = /(\w+)=(.*?)(?=\s+\w+=|\z)/
    tail.join(" ").scan(regex) { |key, value| set key, value.strip }
end

define :echo do
    send tail.join(" ")
end

define :ping do
    send "PONG #{tail.join(" ")}".strip
end