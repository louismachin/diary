require 'socket'
require 'fileutils'
require 'cgi'

$diary_verbs = {}

DIARY_PORT_PATH = File.join(__dir__, '..', '.port')
DIARY_PORT = File.read(DIARY_PORT_PATH)&.to_i || 666
HTTP_PORT = DIARY_PORT + 1

DATA_DIR = File.join(__dir__, '..', 'data')
FileUtils.mkdir_p(DATA_DIR)

def define(verb, &block)
    raise "A block is required to define a verb" unless block_given?
    $diary_verbs[verb.to_s.downcase] = block
end

require_relative './helpers'
require_relative './context'
require_relative './verbs'
require_relative './socket'
require_relative './http'

$server_thread.join