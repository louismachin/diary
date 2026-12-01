require 'socket'
require 'fileutils'

$diary_verbs = {}

DIARY_ACTIONS = ['write', 'read', 'index']

DIARY_PORT_PATH = File.join(__dir__, '..', '.port')
DIARY_PORT = File.read(DIARY_PORT_PATH) || 1734

DATA_DIR = File.join(__dir__, '..', 'data')
FileUtils.mkdir_p(DATA_DIR)

def define(verb, &block)
    raise "A block is required to define a verb" unless block_given?
    $diary_verbs[verb.to_s.downcase] = block
end

require_relative './context'
require_relative './verbs'
require_relative './socket'

$server_thread.join