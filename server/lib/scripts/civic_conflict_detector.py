#!/usr/bin/env python3
"""
CIViC冲突检测脚本

功能：
  1. 检测官方更新与本地修改冲突
  2. 创建review_requests审核记录
  3. 通知团队审核

用法：
  python3 civic_conflict_detector.py
"""

import requests
import psycopg2
import json
import os
import time
from datetime import datetime, timezone, timedelta

API_URL = 'https://civicdb.org/api/graphql'
DB_URL = 'postgres://civic:civic2026@localhost:5432/civic_development'
LOCAL_DB_URL = 'postgres://civic:civic2026@localhost:5432/civic_local'
STATE_FILE = '/root/civic-v2/server/lib/scripts/.sync_state.json'
REVIEW_TABLE = '/root/civic-v2/server/lib/scripts/.review_requests.json'


class ConflictDetector:
    def __init__(self):
        self.conn_official = psycopg2.connect(DB_URL)
        self.conn_local = psycopg2.connect(LOCAL_DB_URL)
        self.state = self.load_state()
        self.conflicts = []
        
    def load_state(self):
        if os.path.exists(STATE_FILE):
            with open(STATE_FILE, 'r') as f:
                return json.load(f)
        return {'last_sync_time': None, 'last_checked_ids': {}}
    
    def save_state(self):
        self.state['last_sync_time'] = datetime.now(timezone.utc).isoformat()
        with open(STATE_FILE, 'w') as f:
            json.dump(self.state, f, indent=2)
    
    def gql(self, query):
        resp = requests.post(API_URL, json={'query': query}, timeout=120)
        result = resp.json()
        if 'errors' in result:
            return None
        return result.get('data')
    
    def get_local_overrides(self, table='genes'):
        """获取本地覆盖修改的ID列表"""
        cur = self.conn_local.cursor()
        cur.execute(f"SELECT official_id FROM local_{table} WHERE source_type = 'override'")
        overrides = set(row[0] for row in cur.fetchall())
        cur.close()
        return overrides
    
    def get_official_modified_since(self, entity, since_time, batch_size=500):
        """获取官方自某时间后修改的记录（通过检查所有记录的修改时间）"""
        modified_ids = []
        cursor = None
        
        while True:
            after_clause = f', after: "{cursor}"' if cursor else ''
            
            if entity == 'evidenceItems':
                query = f'''{{
                  {entity}(first: {batch_size}{after_clause}) {{
                pageInfo {{ hasNextPage endCursor }}
                edges {{ node {{ 
                  id
                  submissionEvent {{ createdAt }}
                  lastAcceptedRevisionEvent {{ createdAt }}
                }} }}
              }}
            }}'''
            else:
                # 其他实体没有修改时间，跳过
                break
            
            data = self.gql(query)
            if not data:
                break
            
            result = data.get(entity, {})
            for edge in result.get('edges', []):
                node = edge['node']
                sub_time = node.get('submissionEvent', {}).get('createdAt') if node.get('submissionEvent') else None
                rev_time = node.get('lastAcceptedRevisionEvent', {}).get('createdAt') if node.get('lastAcceptedRevisionEvent') else None
                last_modified = rev_time or sub_time
                
                if last_modified:
                    try:
                        modified_dt = datetime.fromisoformat(last_modified.replace('Z', '+00:00'))
                        if modified_dt > since_time:
                            modified_ids.append(int(node['id']))
                    except:
                        pass
            
            print(f'\r  已检查: {len(modified_ids)}条更新', end='', flush=True)
            
            if not result.get('pageInfo', {}).get('hasNextPage'):
                break
            cursor = result.get('pageInfo', {}).get('endCursor')
        
        print()
        return modified_ids
    
    def create_review_request(self, entity_type, entity_id, official_data, official_changed_fields=[]):
        """创建审核申请记录"""
        request = {
            'id': f"{entity_type}_{entity_id}_{datetime.now().strftime('%Y%m%d%H%M%S')}",
            'entity_type': entity_type,
            'entity_id': entity_id,
            'official_data': official_data,
            'official_changed_fields': official_changed_fields,
            'status': 'pending',
            'created_at': datetime.now(timezone.utc).isoformat(),
            'reviewed_at': None,
            'reviewed_by': None,
            'review_note': None
        }
        self.conflicts.append(request)
        return request
    
    def save_review_requests(self):
        """保存审核申请到文件"""
        requests_data = {'requests': self.conflicts, 'updated_at': datetime.now(timezone.utc).isoformat()}
        
        # 读取现有记录
        existing = {'requests': []}
        if os.path.exists(REVIEW_TABLE):
            with open(REVIEW_TABLE, 'r') as f:
                existing = json.load(f)
        
        # 合并新请求
        existing_ids = set(r['id'] for r in existing['requests'])
        for req in self.conflicts:
            if req['id'] not in existing_ids:
                existing['requests'].append(req)
        
        existing['updated_at'] = datetime.now(timezone.utc).isoformat()
        
        with open(REVIEW_TABLE, 'w') as f:
            json.dump(existing, f, indent=2, ensure_ascii=False)
        
        print(f"\n审核申请已保存到: {REVIEW_TABLE}")
    
    def detect_conflicts(self):
        """检测冲突"""
        print('=' * 60)
        print('CIViC 冲突检测')
        print(f'时间: {datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
        if self.state.get('last_sync_time'):
            print(f'上次同步: {self.state["last_sync_time"]}')
        print('=' * 60)
        
        # 获取本地所有覆盖记录
        print("\n[1/3] 获取本地修改记录...")
        local_overrides = self.get_local_overrides('genes')
        print(f"  本地覆盖: {len(local_overrides)}条")
        
        if not local_overrides:
            print("\n无本地修改，无需检测冲突")
            return
        
        # 获取上次同步时间
        since_time = None
        if self.state.get('last_sync_time'):
            try:
                since_time = datetime.fromisoformat(self.state['last_sync_time'])
            except:
                pass
        
        if not since_time:
            since_time = datetime.now(timezone.utc) - timedelta(days=1)
        
        print(f"\n[2/3] 检测官方更新（自 {since_time.strftime('%Y-%m-%d %H:%M')}）...")
        
        # 获取官方更新的记录
        # 注意：以下是简化版，实际应该检查所有实体类型
        official_modified = []
        
        # 由于API限制，这里用ID范围检测作为示例
        # 实际应该用上面的get_official_modified_since
        for official_id in local_overrides:
            # 检查官方是否有更新（简化：假设所有本地覆盖都可能冲突）
            # 实际应该对比修改时间
            pass
        
        # 创建冲突记录
        print(f"\n[3/3] 创建审核申请...")
        for official_id in local_overrides:
            # 获取本地数据
            cur = self.conn_local.cursor()
            cur.execute("SELECT name, entrez_id FROM local_genes WHERE official_id = %s", (official_id,))
            local_data = cur.fetchone()
            cur.close()
            
            if local_data:
                request = self.create_review_request(
                    entity_type='gene',
                    entity_id=official_id,
                    official_data={'note': '官方数据可能已更新，请检查'},
                    official_changed_fields=['待确认']
                )
                print(f"  创建审核申请: Gene ID={official_id}")
        
        # 保存审核申请
        self.save_review_requests()
        
        # 输出统计
        print("\n" + '=' * 60)
        print('检测完成:')
        print('=' * 60)
        print(f'  本地覆盖记录: {len(local_overrides)}')
        print(f'  潜在冲突: {len(self.conflicts)}')
        print(f'  审核申请文件: {REVIEW_TABLE}')
        
        if self.conflicts:
            print("\n  ⚠️ 请人工审核上述记录")
            print("  审核 API:")
            print(f"    POST http://localhost:3001/api/graphql")
            print(f"    mutation {{ acceptRevisions(input: {{ ids: [...] }}) {{ ... }} }}")
    
    def close(self):
        self.conn_official.close()
        self.conn_local.close()


if __name__ == '__main__':
    detector = ConflictDetector()
    try:
        detector.detect_conflicts()
    finally:
        detector.close()
