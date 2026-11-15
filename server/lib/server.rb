require 'socket'
require 'fileutils'

$diary_verbs = {}

DIARY_ACTIONS = ['WRITE', 'READ', 'INDEX']

diary_port_path = File.join(__dir__, '..', '.port')
DIARY_PORT = File.read(diary_port_path) || 1734

DATA_DIR = File.join(__dir__, '..', 'data')
FileUtils.mkdir_p(DATA_DIR)

require_relative './context'
require_relative './blocks'
require_relative './verbs'
require_relative './socket'