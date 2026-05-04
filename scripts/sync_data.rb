#!/usr/bin/env ruby
# CIViC数据同步脚本 - 从官网GraphQL API同步到本地数据库
require 'net/http'
require 'json'
require 'uri'

API_URL = 'https://civicdb.org/api/graphql'

def graphql_query(query, variables = {})
  uri = URI(API_URL)
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = true
  
  request = Net::HTTP::Post.new(uri.path)
  request['Content-Type'] = 'application/json'
  request.body = { query: query, variables: variables }.to_json
  
  response = http.request(request)
  JSON.parse(response.body)
end

def fetch_all_entities(entity_name, fields, batch_size = 1000)
  all_data = []
  cursor = nil
  total = 0
  
  loop do
    after = cursor ? ", after: \"#{cursor}\"" : ""
    query = <<-GRAPHQL
      {
        #{entity_name}(first: #{batch_size}#{after}) {
          totalCount
          pageInfo { hasNextPage endCursor }
          edges {
            node { #{fields} }
          }
        }
      }
    GRAPHQL
    
    result = graphql_query(query)
    
    if result['errors']
      puts "Error fetching #{entity_name}: #{result['errors']}"
      break
    end
    
    data = result['data'][entity_name]
    edges = data['edges']
    total = data['totalCount']
    
    edges.each { |edge| all_data << edge['node'] }
    
    puts "  #{entity_name}: #{all_data.size}/#{total}"
    
    break unless data['pageInfo']['hasNextPage']
    cursor = data['pageInfo']['endCursor']
  end
  
  all_data
end

puts "=== 开始同步CIViC数据 ==="

# 1. 同步疾病(Diseases)
puts "正在同步疾病..."
diseases = fetch_all_entities('diseases', 'id name doid diseaseUrl')
puts "疾病完成: #{diseases.size}条"

# 返回数据供后续处理
{ diseases: diseases }
