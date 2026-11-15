namespace :client do
    INSTALL_DIR = ENV.fetch("INSTALL_DIR", "/opt/homebrew/bin")

    task :build do
        server = File.read(File.join(__dir__, 'server', '.server')).strip
        sh "rm -f diary"
        sh "nim c -d:release -d:ssl -d:diaryServer=#{server} -o:diary client/diary.nim"
        sh "chmod +x diary"
    end

    task :install => :build do
        sh "install -m 755 diary #{INSTALL_DIR}/diary"
    end
end

namespace :server do
    task :run do
        require_relative 'server/lib/server'
    end
end