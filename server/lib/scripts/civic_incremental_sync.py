#!/usr/bin/env python3
"""
CIViC增量同步脚本（支持新增+修改检测）

核心逻辑：
  1. 获取所有记录的ID + 修改时间（约2分钟）
  2. 对比找出在上次同步之后修改的记录
  3. 只获取这些记录的完整数据并更新（几秒到几十秒）

性能：每日运行约2-3分钟，而非几小时
支持：新增数据 + 历史数据修改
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
REVIEW_FILE = '/root/civic-v2/server/lib/scripts/.review_requests.json'

# Enum映射
EVIDENCE_TYPES = {'DIAGNOSTIC': 0, 'PROGNOSTIC': 1, 'PREDICTIVE': 2, 'PREDISPOSING': 3, 'FUNCTIONAL': 4, 'ONCOGENIC': 5}
EVIDENCE_LEVELS = {'A': 0, 'B': 1, 'C': 2, 'D': 3, 'E': 4}
EVIDENCE_DIRECTIONS = {'SUPPORTS': 0, 'DOES_NOT_SUPPORT': 1, 'NA': 2}
SIGNIFICANCES = {
    'SENSITIVITYRESPONSE': 0, 'RESISTANCE': 1, 'BETTEROUTCOME': 2, 'POOROUTCOME': 3,
    'POSITIVE': 4, 'NEGATIVE': 5, 'NA': 6, 'ADVERSERESPONSE': 7, 'PATHOGENIC': 8,
    'LIKELYPATHOGENIC': 9, 'BENIGN': 10, 'LIKELYBENIGN': 11, 'UNCERTAINSINGIFICANCE': 12,
    'REDUCEDSENSITIVITY': 13, 'GAINOFFUNCTION': 14, 'LOSSOFFUNCTION': 15,
    'UNALTEREDFUNCTION': 16, 'NEOMORPHIC': 17, 'UNKNOWN': 18, 'DOMINANTNEGATIVE': 19,
    'ONCOGENIC': 20, 'LIKELYONCOGENIC': 21, 'PREDISPOSITION': 22, 'PROTECTIVENESS': 23, 'ONCOGENICITY': 24
}
SOURCE_TYPES = {'PubMed': 0, 'ASCO': 1, 'ASH': 2}


class IncrementalSync:
    def __init__(self):
        self.conn = psycopg2.connect(DB_URL)
        self.cur = self.conn.cursor()
        self.state = self.load_state()
        self.stats = {'new': 0, 'modified': 0, 'unchanged': 0, 'conflicts': 0}
        self.conflicts = []
        self.local_overrides = self.get_local_overrides()
        
    def load_state(self):
        if os.path.exists(STATE_FILE):
            with open(STATE_FILE, 'r') as f:
                return json.load(f)
        return {'last_sync_time': None}
    
    def save_state(self):
        self.state['last_sync_time'] = datetime.now(timezone.utc).isoformat()
        with open(STATE_FILE, 'w') as f:
            json.dump(self.state, f, indent=2)
    
    def gql(self, query):
        resp = requests.post(API_URL, json={'query': query}, timeout=120)
        result = resp.json()
        if 'errors' in result:
            print(f"  GraphQL Error: {result['errors'][0]['message']}")
            return None
        return result.get('data')
    
    def get_all_modified_times(self, entity, batch_size=500):
        """获取所有记录的ID和修改时间（轻量请求）"""
        records = {}
        cursor = None
        
        while True:
            after_clause = f', after: "{cursor}"' if cursor else ''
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
            
            data = self.gql(query)
            if not data:
                break
            
            result = data.get(entity, {})
            for edge in result.get('edges', []):
                node = edge['node']
                sub_time = node.get('submissionEvent', {}).get('createdAt') if node.get('submissionEvent') else None
                rev_time = node.get('lastAcceptedRevisionEvent', {}).get('createdAt') if node.get('lastAcceptedRevisionEvent') else None
                last_modified = rev_time or sub_time
                records[int(node['id'])] = last_modified
            
            print(f'\r  已获取: {len(records)}条', end='', flush=True)
            
            if not result.get('pageInfo', {}).get('hasNextPage'):
                break
            cursor = result.get('pageInfo', {}).get('endCursor')
        
        print()
        return records
    
    def get_local_data(self, table):
        """获取本地所有记录的ID和updated_at"""
        self.cur.execute(f"SELECT id, updated_at FROM {table}")
        return {row[0]: row[1] for row in self.cur.fetchall()}
    
    def fetch_by_ids(self, entity, ids, fields, batch_size=100):
        """按ID批量获取完整数据"""
        items = []
        id_list = sorted(ids)
        
        for i in range(0, len(id_list), batch_size):
            batch = id_list[i:i+batch_size]
            ids_str = ','.join(str(x) for x in batch)
            query = f'{{ {entity}(ids: [{ids_str}]) {{ edges {{ node {{ id {fields} }} }} }} }}'
            data = self.gql(query)
            if data:
                for edge in data.get(entity, {}).get('edges', []):
                    items.append(edge['node'])
            print(f'\r  获取数据: {len(items)}/{len(ids)}', end='', flush=True)
        
        print()
        return items
    
    def insert_evidence(self, e):
        mp_id = e.get('molecularProfile', {}).get('id') if e.get('molecularProfile') else None
        disease_id = e.get('disease', {}).get('id') if e.get('disease') else None
        source_id = e.get('source', {}).get('id') if e.get('source') else None
        
        ev_level = EVIDENCE_LEVELS.get(e.get('evidenceLevel'))
        ev_type = EVIDENCE_TYPES.get(e.get('evidenceType'))
        ev_dir = EVIDENCE_DIRECTIONS.get(e.get('evidenceDirection'))
        sig = SIGNIFICANCES.get(e.get('significance'))
        
        try:
            self.cur.execute("""
                INSERT INTO evidence_items (id, description, evidence_level, evidence_type, 
                    evidence_direction, significance, status, molecular_profile_id, disease_id, 
                    source_id, created_at, updated_at)
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET 
                    description = EXCLUDED.description,
                    evidence_level = COALESCE(EXCLUDED.evidence_level, evidence_items.evidence_level),
                    status = EXCLUDED.status,
                    updated_at = NOW()
            """, (e['id'], e.get('description', ''), ev_level, ev_type, ev_dir, sig,
                  e.get('status'), mp_id, disease_id, source_id))
        except Exception:
            self.conn.rollback()
            self.cur = self.conn.cursor()
    
    def sync_evidence_items(self):
        """同步证据数据（支持新增+修改）"""
        print("\n[evidence_items]")
        
        # 1. 获取官方所有记录的修改时间
        print("  获取官方修改时间...")
        start = time.time()
        official_times = self.get_all_modified_times('evidenceItems')
        print(f"  耗时: {time.time()-start:.1f}秒，共{len(official_times)}条")
        
        # 2. 获取本地数据
        local_data = self.get_local_data('evidence_items')
        print(f"  本地: {len(local_data)}条")
        
        # 3. 找出需要同步的记录
        sync_ids = []
        is_new = []
        
        for evid, modified_str in official_times.items():
            if evid not in local_data:
                # 新增记录
                sync_ids.append(evid)
                is_new.append(True)
            else:
                # 检查是否修改过
                if modified_str:
                    try:
                        modified = datetime.fromisoformat(modified_str.replace('Z', '+00:00'))
                        local_updated = local_data[evid]
                        if local_updated is None or modified.replace(tzinfo=None) > local_updated.replace(tzinfo=None):
                            sync_ids.append(evid)
                            is_new.append(False)
                    except:
                        pass
        
        if not sync_ids:
            print("  ✓ 无需同步")
            return
        
        new_count = sum(is_new)
        mod_count = len(is_new) - new_count
        print(f"  需同步: {len(sync_ids)}条（新增{new_count}，修改{mod_count}）")
        
        # 4. 获取完整数据并同步
        items = self.fetch_by_ids('evidenceItems', sync_ids,
            'description evidenceLevel evidenceType evidenceDirection significance status molecularProfile { id } disease { id } source { id }')
        
        for i, item in enumerate(items):
            item_id = int(item['id'])
            is_item_new = is_new[i] if i < len(is_new) else True
            
            # 冲突检测：如果该ID在本地数据库中被覆盖修改
            if not is_item_new and self.check_conflict('evidence_items', item_id):
                # 创建审核申请，不自动覆盖
                self.create_review_request(
                    entity_type='evidence_item',
                    entity_id=item_id,
                    reason=f'官方更新了此条数据，但本地已有修改（source_type=override）'
                )
                self.stats['conflicts'] += 1
                print(f"  ⚠️ 冲突: Evidence ID={item_id} 已跳过（本地已修改）")
                continue
            
            self.insert_evidence(item)
        
        self.conn.commit()
        self.stats['new'] += new_count
        self.stats['modified'] += mod_count
        print(f"  ✓ 已同步")
    
    def sync_molecular_profiles(self):
        """同步分子特征"""
        print("\n[molecular_profiles]")
        
        # 简化：只同步新增和缺失数据
        self.cur.execute("SELECT COUNT(*), COALESCE(MAX(id), 0) FROM molecular_profiles")
        local_count, local_max = self.cur.fetchone()
        
        data = self.gql('{ molecularProfiles(first: 0) { totalCount } }')
        if not data:
            return
        official_total = data['molecularProfiles']['totalCount']
        
        print(f"  本地: {local_count}, 官方: {official_total}")
        
        if official_total <= local_count:
            print("  ✓ 无新增")
            return
        
        # 获取所有ID找缺失
        print("  获取官方ID列表...")
        official_times = self.get_all_modified_times('molecularProfiles')
        
        self.cur.execute("SELECT id FROM molecular_profiles")
        local_ids = set(row[0] for row in self.cur.fetchall())
        
        missing = set(official_times.keys()) - local_ids
        if not missing:
            print("  无缺失数据")
            return
        
        print(f"  缺失: {len(missing)}条")
        
        items = self.fetch_by_ids('molecularProfiles', missing, 'name description deprecated')
        
        for item in items:
            try:
                self.cur.execute("""
                    INSERT INTO molecular_profiles (id, name, description, deprecated, evidence_score, created_at, updated_at)
                    VALUES (%s, %s, %s, %s, 0, NOW(), NOW())
                    ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name
                """, (item['id'], item['name'], item.get('description'), item.get('deprecated', False)))
            except:
                self.conn.rollback()
                self.cur = self.conn.cursor()
        
        self.conn.commit()
        self.stats['new'] += len(items)
        print(f"  ✓ 已同步: {len(items)}条")
    
    def get_local_overrides(self):
        """获取本地civic_local中被覆盖修改的官方ID列表"""
        overrides = {}
        try:
            conn_local = psycopg2.connect(LOCAL_DB_URL)
            cur_local = conn_local.cursor()
            # 检查各本地表中的override记录
            for table in ['local_genes', 'local_evidence_items', 'local_molecular_profiles']:
                try:
                    cur_local.execute(f"SELECT official_id, source_type FROM {table} WHERE source_type = 'override'")
                    for row in cur_local.fetchall():
                        overrides.setdefault(table, set()).add(row[0])
                except Exception:
                    pass
            cur_local.close()
            conn_local.close()
        except Exception:
            pass
        return overrides
    
    def check_conflict(self, table, record_id):
        """检查记录是否与本地修改冲突"""
        table_map = {
            'evidence_items': 'local_evidence_items',
            'genes': 'local_genes',
            'molecular_profiles': 'local_molecular_profiles'
        }
        local_table = table_map.get(table)
        if local_table and local_table in self.local_overrides:
            if record_id in self.local_overrides[local_table]:
                return True
        return False
    
    def create_review_request(self, entity_type, entity_id, reason):
        """创建审核申请"""
        request = {
            'id': f"{entity_type}_{entity_id}_{int(time.time())}",
            'entity_type': entity_type,
            'entity_id': entity_id,
            'reason': reason,
            'status': 'pending',
            'created_at': datetime.now(timezone.utc).isoformat()
        }
        self.conflicts.append(request)
        return request
    
    def save_review_requests(self):
        """保存审核申请"""
        existing = {'requests': []}
        if os.path.exists(REVIEW_FILE):
            with open(REVIEW_FILE, 'r') as f:
                existing = json.load(f)
        
        existing_ids = set(r['id'] for r in existing['requests'])
        for req in self.conflicts:
            if req['id'] not in existing_ids:
                existing['requests'].append(req)
        
        existing['updated_at'] = datetime.now(timezone.utc).isoformat()
        with open(REVIEW_FILE, 'w') as f:
            json.dump(existing, f, indent=2, ensure_ascii=False)
    
    def run(self):
        """执行同步"""
        start_time = time.time()
        print('=' * 60)
        print('CIViC 增量同步（支持新增+修改）')
        print(f'时间: {datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
        if self.state.get('last_sync_time'):
            print(f'上次同步: {self.state["last_sync_time"][:19]}')
        print('=' * 60)
        
        try:
            self.sync_evidence_items()
            self.sync_molecular_profiles()
            
            # 保存审核申请（如果有冲突）
            if self.conflicts:
                self.save_review_requests()
            
            self.save_state()
            
            elapsed = time.time() - start_time
            print('\n' + '=' * 60)
            print('同步完成:')
            print('=' * 60)
            
            total = self.stats['new'] + self.stats['modified']
            if total == 0 and self.stats['conflicts'] == 0:
                print('  无需同步（所有数据已是最新）')
            else:
                print(f'  新增: {self.stats["new"]}条')
                print(f'  更新: {self.stats["modified"]}条')
                if self.stats['conflicts'] > 0:
                    print(f'  ⚠️ 冲突: {self.stats["conflicts"]}条（已跳过，需人工审核）')
                    print(f'  审核文件: {REVIEW_FILE}')
            
            print(f'\n总耗时: {elapsed:.1f}秒')
            print(f'完成: {datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
            
        except Exception as e:
            print(f'\n错误: {e}')
            import traceback
            traceback.print_exc()
        finally:
            self.cur.close()
            self.conn.close()


if __name__ == '__main__':
    IncrementalSync().run()
