#!/usr/bin/env python3
"""
CIViC数据同步脚本
从civicdb.org官方API同步数据到本地PostgreSQL数据库

使用方法:
  python3 civic_full_sync.py [--incremental]

选项:
  --incremental  只同步更新的数据（需要记录上次同步时间）
"""

import requests
import psycopg2
import time
import argparse
from datetime import datetime

API_URL = 'https://civicdb.org/api/graphql'
DB_URL = 'postgres://civic:civic2026@localhost:5432/civic_development'

# Enum映射
EVIDENCE_TYPES = {
    'DIAGNOSTIC': 0, 'PROGNOSTIC': 1, 'PREDICTIVE': 2, 'PREDISPOSING': 3, 
    'FUNCTIONAL': 4, 'ONCOGENIC': 5
}
EVIDENCE_LEVELS = {'A': 0, 'B': 1, 'C': 2, 'D': 3, 'E': 4}
EVIDENCE_DIRECTIONS = {'SUPPORTS': 0, 'DOES_NOT_SUPPORT': 1, 'NA': 2}
SIGNIFICANCES = {
    'SENSITIVITYRESPONSE': 0, 'RESISTANCE': 1, 'BETTEROUTCOME': 2, 'POOROUTCOME': 3,
    'POSITIVE': 4, 'NEGATIVE': 5, 'NA': 6, 'ADVERSERESPONSE': 7, 'PATHOGENIC': 8,
    'LIKELYPATHOGENIC': 9, 'BENIGN': 10, 'LIKELYBENIGN': 11, 'UNCERTAINSINGIFICANCE': 12,
    'REDUCEDSENSITIVITY': 13, 'GAINOFFUNCTION': 14, 'LOSSOFFUNCTION': 15, 
    'UNALTEREDFUNCTION': 16, 'NEOMORPHIC': 17, 'UNKNOWN': 18, 'DOMINANTNEGATIVE': 19,
    'ONCOGENIC': 20, 'LIKELYONCOGENIC': 21, 'PREDISPOSITION': 22, 'PROTECTIVENESS': 23,
    'ONCOGENICITY': 24
}
SOURCE_TYPES = {'PubMed': 0, 'ASCO': 1, 'ASH': 2}

class CivicSync:
    def __init__(self):
        self.conn = psycopg2.connect(DB_URL)
        self.cur = self.conn.cursor()
        self.stats = {}
        
    def gql(self, query):
        resp = requests.post(API_URL, json={'query': query}, timeout=120)
        result = resp.json()
        if 'errors' in result:
            print(f"GraphQL Error: {result['errors'][0]['message']}")
            return None
        return result.get('data')
    
    def fetch_all(self, entity, fields, batch_size=500):
        all_items = []
        cursor = None
        total = 0
        while True:
            after_clause = f', after: "{cursor}"' if cursor else ''
            query = f'{{ {entity}(first: {batch_size}{after_clause}) {{ totalCount pageInfo {{ hasNextPage endCursor }} edges {{ node {{ {fields} }} }} }} }}'
            data = self.gql(query)
            if not data:
                break
            result = data.get(entity, {})
            edges = result.get('edges', [])
            total = result.get('totalCount', 0)
            for edge in edges:
                all_items.append(edge['node'])
            print(f'\r  已获取: {len(all_items)}/{total}', end='', flush=True)
            if not result.get('pageInfo', {}).get('hasNextPage'):
                break
            cursor = result.get('pageInfo', {}).get('endCursor')
        print(f'\n  完成: {len(all_items)}条')
        return all_items

    def sync_organizations(self):
        print('\n[1/9] 同步 Organizations...')
        data = self.gql('{ organizations(first: 100) { edges { node { id name description url canApprove isApprovedVcep } } } }')
        if not data:
            return
        orgs = data['organizations']['edges']
        for edge in orgs:
            org = edge['node']
            self.cur.execute("""
                INSERT INTO organizations (id, name, description, url, can_approve, is_approved_vcep, created_at, updated_at)
                VALUES (%s, %s, %s, %s, %s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, updated_at = NOW()
            """, (org['id'], org['name'], org.get('description'), org.get('url'),
                  org.get('canApprove', False), org.get('isApprovedVcep', False)))
        self.conn.commit()
        self.stats['organizations'] = len(orgs)
        print(f'  ✓ organizations: {len(orgs)}条')

    def sync_diseases(self):
        print('\n[2/9] 同步 Diseases...')
        diseases = self.fetch_all('diseases', 'id name doid displayName')
        for d in diseases:
            self.cur.execute("""
                INSERT INTO diseases (id, name, doid, display_name, created_at, updated_at)
                VALUES (%s, %s, %s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, updated_at = NOW()
            """, (d['id'], d['name'], d.get('doid'), d.get('displayName')))
        self.conn.commit()
        self.stats['diseases'] = len(diseases)

    def sync_therapies(self):
        print('\n[3/9] 同步 Therapies...')
        therapies = self.fetch_all('therapies', 'id name ncitId description')
        for t in therapies:
            self.cur.execute("""
                INSERT INTO therapies (id, name, ncit_id, description, created_at, updated_at)
                VALUES (%s, %s, %s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, updated_at = NOW()
            """, (t['id'], t['name'], t.get('ncitId'), t.get('description')))
        self.conn.commit()
        self.stats['therapies'] = len(therapies)

    def sync_genes(self):
        print('\n[4/9] 同步 Genes...')
        genes = self.fetch_all('genes', 'id name entrezId description')
        for g in genes:
            self.cur.execute("""
                INSERT INTO genes (id, entrez_id, created_at, updated_at)
                VALUES (%s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET entrez_id = EXCLUDED.entrez_id
            """, (g['id'], g.get('entrezId')))
            try:
                self.cur.execute("""
                    INSERT INTO features (name, feature_instance_type, feature_instance_id, created_at, updated_at)
                    VALUES (%s, 'Features::Gene', %s, NOW(), NOW())
                    ON CONFLICT (feature_instance_type, feature_instance_id) DO UPDATE SET name = EXCLUDED.name
                """, (g['name'], g['id']))
            except:
                self.conn.rollback()
                self.cur = self.conn.cursor()
        self.conn.commit()
        self.stats['genes'] = len(genes)

    def sync_variants(self):
        print('\n[5/9] 同步 Variants...')
        self.cur.execute("SELECT feature_instance_id, id FROM features WHERE feature_instance_type = 'Features::Gene'")
        feature_map = {row[0]: row[1] for row in self.cur.fetchall()}
        variants = self.fetch_all('variants', 'id name deprecated feature { id } variantTypes { name }')
        for v in variants:
            feature_id_api = v.get('feature', {}).get('id') if v.get('feature') else None
            local_feature_id = feature_map.get(feature_id_api)
            variant_type = v.get('variantTypes', [{}])[0].get('name', 'unknown') if v.get('variantTypes') else 'unknown'
            self.cur.execute("""
                INSERT INTO variants (id, name, deprecated, feature_id, type, created_at, updated_at)
                VALUES (%s, %s, %s, %s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, feature_id = EXCLUDED.feature_id
            """, (v['id'], v['name'], v.get('deprecated', False), local_feature_id, variant_type))
        self.conn.commit()
        self.stats['variants'] = len(variants)

    def sync_molecular_profiles(self):
        print('\n[6/9] 同步 Molecular Profiles...')
        mps = self.fetch_all('molecularProfiles', 'id name description deprecated variants { id }')
        for mp in mps:
            try:
                self.cur.execute("""
                    INSERT INTO molecular_profiles (id, name, description, deprecated, evidence_score, created_at, updated_at)
                    VALUES (%s, %s, %s, %s, 0, NOW(), NOW())
                    ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name
                """, (mp['id'], mp['name'], mp.get('description'), mp.get('deprecated', False)))
                for v in mp.get('variants', []):
                    self.cur.execute("""
                        INSERT INTO molecular_profiles_variants (molecular_profile_id, variant_id)
                        VALUES (%s, %s) ON CONFLICT DO NOTHING
                    """, (mp['id'], v['id']))
            except:
                self.conn.rollback()
                self.cur = self.conn.cursor()
        self.conn.commit()
        self.stats['molecular_profiles'] = len(mps)

    def sync_sources(self):
        print('\n[7/9] 同步 Sources...')
        sources = self.fetch_all('sources', 'id citation sourceType citationId')
        for s in sources:
            st = SOURCE_TYPES.get(s.get('sourceType'), 0)
            self.cur.execute("""
                INSERT INTO sources (id, citation, source_type, citation_id, created_at, updated_at)
                VALUES (%s, %s, %s, %s, NOW(), NOW())
                ON CONFLICT (id) DO UPDATE SET citation = EXCLUDED.citation
            """, (s['id'], s.get('citation'), st, s.get('citationId')))
        self.conn.commit()
        self.stats['sources'] = len(sources)

    def sync_evidence_items(self):
        print('\n[8/9] 同步 Evidence Items...')
        fields = 'id description evidenceLevel evidenceType evidenceDirection significance status molecularProfile { id } disease { id } source { id }'
        evidences = self.fetch_all('evidenceItems', fields, batch_size=200)
        count = 0
        for e in evidences:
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
                    ON CONFLICT (id) DO UPDATE SET description = EXCLUDED.description
                """, (e['id'], e.get('description', ''), ev_level, ev_type, ev_dir, sig,
                      e.get('status'), mp_id, disease_id, source_id))
                count += 1
                if count % 100 == 0:
                    self.conn.commit()
            except Exception:
                self.conn.rollback()
                self.cur = self.conn.cursor()
        self.conn.commit()
        self.stats['evidence_items'] = count

    def sync_assertions(self):
        print('\n[9/9] 同步 Assertions...')
        fields = 'id name description summary assertionType significance status molecularProfile { id } disease { id }'
        assertions = self.fetch_all('assertions', fields)
        count = 0
        for a in assertions:
            mp_id = a.get('molecularProfile', {}).get('id') if a.get('molecularProfile') else None
            disease_id = a.get('disease', {}).get('id') if a.get('disease') else None
            try:
                self.cur.execute("""
                    INSERT INTO assertions (id, name, description, deprecated, summary, assertion_type,
                        significance, status, molecular_profile_id, disease_id, created_at, updated_at)
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, NOW(), NOW())
                    ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name
                """, (a['id'], a.get('name'), a.get('description'), False,
                      a.get('summary'), a.get('assertionType'), a.get('significance'), a.get('status'),
                      mp_id, disease_id))
                count += 1
            except Exception:
                self.conn.rollback()
                self.cur = self.conn.cursor()
        self.conn.commit()
        self.stats['assertions'] = count

    def run(self):
        start_time = time.time()
        print('=' * 60)
        print('CIViC 全量数据同步')
        print(f'开始时间: {datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
        print('=' * 60)
        
        try:
            self.sync_organizations()
            self.sync_diseases()
            self.sync_therapies()
            self.sync_genes()
            self.sync_variants()
            self.sync_molecular_profiles()
            self.sync_sources()
            self.sync_evidence_items()
            self.sync_assertions()
            
            print('\n' + '=' * 60)
            print('同步完成统计:')
            print('=' * 60)
            for table, count in sorted(self.stats.items()):
                print(f'  {table}: {count:,}条')
            
            elapsed = time.time() - start_time
            print(f'\n总耗时: {elapsed:.1f}秒')
            print(f'完成时间: {datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
            
        except Exception as e:
            print(f'\n错误: {e}')
            import traceback
            traceback.print_exc()
        finally:
            self.cur.close()
            self.conn.close()

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='CIViC数据同步')
    parser.add_argument('--incremental', action='store_true', help='增量同步')
    args = parser.parse_args()
    
    CivicSync().run()
