Searchkick.queue_name = :default

# Elasticsearch URL配置
Searchkick.client = Elasticsearch::Client.new(
  url: ENV['ELASTICSEARCH_URL'] || 'http://localhost:9200'
)
