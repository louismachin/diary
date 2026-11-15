define :diary do
    self.action = tail.first
end

define :set do
    tail.each { |word| set *word.split('=') }
end

define :echo do
    send tail.join(" ")
end

define :ping do
    send "PONG #{tail.join(" ")}".strip
end

define :end do
    dump
    halt "Halted."
end