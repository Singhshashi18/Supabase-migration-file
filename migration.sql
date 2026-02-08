-- ==========================================
-- JIJI BACKEND - COMPLETE SUPABASE MIGRATION
-- ==========================================
-- Run this script in your Supabase SQL Editor
-- This includes: Schema, RLS Policies, Storage Setup

-- MAIN SCHEMA AND RLS POLICIES
-- ================================
-- Jiji Backend Database Schema
-- This script creates all necessary tables and sets up Row Level Security (RLS)

-- Enable necessary extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- ========================================
-- PROFILES TABLE
-- ========================================
CREATE TABLE IF NOT EXISTS profiles (
  id UUID NOT NULL PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT NOT NULL,
  full_name TEXT,
  preferences JSONB DEFAULT '{
    "language": "en",
    "theme": "light",
    "responseLength": "medium",
    "includeResources": true
  }',
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL
);

-- Add indexes for profiles
CREATE INDEX IF NOT EXISTS profiles_email_idx ON profiles(email);
CREATE INDEX IF NOT EXISTS profiles_created_at_idx ON profiles(created_at);

-- ========================================
-- RESOURCES TABLE
-- ========================================
CREATE TABLE IF NOT EXISTS resources (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  title TEXT NOT NULL,
  description TEXT,
  type TEXT NOT NULL CHECK (type IN ('presentation', 'video', 'document')),
  url TEXT,
  file_path TEXT,
  storage_bucket TEXT,
  topics TEXT[] DEFAULT '{}',
  difficulty TEXT CHECK (difficulty IN ('beginner', 'intermediate', 'advanced')),
  duration INTEGER, -- in minutes
  relevance_score DECIMAL(3,2) DEFAULT 0.5 CHECK (relevance_score >= 0 AND relevance_score <= 1),
  access_count INTEGER DEFAULT 0,
  is_active BOOLEAN DEFAULT TRUE,
  metadata JSONB DEFAULT '{}',
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL,
  created_by UUID REFERENCES auth.users(id)
);

-- Add indexes for resources
CREATE INDEX IF NOT EXISTS resources_type_idx ON resources(type);
CREATE INDEX IF NOT EXISTS resources_topics_idx ON resources USING GIN(topics);
CREATE INDEX IF NOT EXISTS resources_relevance_idx ON resources(relevance_score DESC);
CREATE INDEX IF NOT EXISTS resources_active_idx ON resources(is_active) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS resources_title_search_idx ON resources USING GIN(to_tsvector('english', title));
CREATE INDEX IF NOT EXISTS resources_description_search_idx ON resources USING GIN(to_tsvector('english', description));

-- ========================================
-- QUERIES TABLE
-- ========================================
CREATE TABLE IF NOT EXISTS queries (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  query_text TEXT NOT NULL,
  response JSONB NOT NULL,
  status TEXT DEFAULT 'completed' CHECK (status IN ('pending', 'processing', 'completed', 'failed')),
  metadata JSONB DEFAULT '{}',
  processing_time_ms INTEGER,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL
);

-- Add indexes for queries
CREATE INDEX IF NOT EXISTS queries_user_id_idx ON queries(user_id);
CREATE INDEX IF NOT EXISTS queries_created_at_idx ON queries(created_at DESC);
CREATE INDEX IF NOT EXISTS queries_status_idx ON queries(status);
CREATE INDEX IF NOT EXISTS queries_text_search_idx ON queries USING GIN(to_tsvector('english', query_text));

-- ========================================
-- STORAGE BUCKETS
-- ========================================
-- Note: These need to be created via Supabase Dashboard or API
-- INSERT INTO storage.buckets (id, name, public) VALUES
--   ('presentations', 'presentations', false),
--   ('videos', 'videos', false);

-- ========================================
-- ROW LEVEL SECURITY (RLS) POLICIES
-- ========================================

-- Enable RLS on all tables
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE resources ENABLE ROW LEVEL SECURITY;
ALTER TABLE queries ENABLE ROW LEVEL SECURITY;

-- ========================================
-- PROFILES RLS POLICIES
-- ========================================

-- Users can view their own profile
CREATE POLICY "Users can view own profile" 
  ON profiles FOR SELECT 
  USING (auth.uid() = id);

-- Users can insert their own profile
CREATE POLICY "Users can insert own profile" 
  ON profiles FOR INSERT 
  WITH CHECK (auth.uid() = id);

-- Users can update their own profile
CREATE POLICY "Users can update own profile" 
  ON profiles FOR UPDATE 
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- ========================================
-- RESOURCES RLS POLICIES
-- ========================================

-- All authenticated users can view active resources
CREATE POLICY "Authenticated users can view active resources" 
  ON resources FOR SELECT 
  USING (is_active = true AND auth.role() = 'authenticated');

-- Anonymous users can view active resources (for demo purposes)
CREATE POLICY "Anonymous users can view active resources" 
  ON resources FOR SELECT 
  USING (is_active = true);

-- Only service role can modify resources
CREATE POLICY "Service role can manage resources" 
  ON resources FOR ALL 
  USING (auth.role() = 'service_role');

-- ========================================
-- QUERIES RLS POLICIES  
-- ========================================

-- Users can view their own queries
CREATE POLICY "Users can view own queries" 
  ON queries FOR SELECT 
  USING (auth.uid() = user_id);

-- Users can insert their own queries
CREATE POLICY "Users can insert own queries" 
  ON queries FOR INSERT 
  WITH CHECK (auth.uid() = user_id);

-- Service role can manage all queries
CREATE POLICY "Service role can manage queries" 
  ON queries FOR ALL 
  USING (auth.role() = 'service_role');

-- ========================================
-- HELPER FUNCTIONS
-- ========================================

-- Function to increment resource access count
CREATE OR REPLACE FUNCTION increment_resource_access(resource_id UUID)
RETURNS VOID AS $$
BEGIN
  UPDATE resources 
  SET access_count = access_count + 1,
      updated_at = NOW()
  WHERE id = resource_id AND is_active = true;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Function to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create triggers to automatically update updated_at
CREATE TRIGGER update_profiles_updated_at 
  BEFORE UPDATE ON profiles 
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_resources_updated_at 
  BEFORE UPDATE ON resources 
  FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ========================================
-- SAMPLE DATA (for development)
-- ========================================

-- Insert sample resources
INSERT INTO resources (title, description, type, url, topics, difficulty, duration, relevance_score, file_path, storage_bucket) VALUES
  (
    'Introduction to Retrieval-Augmented Generation (RAG)',
    'Comprehensive presentation covering RAG fundamentals, architecture, and implementation strategies for building AI systems that combine retrieval and generation.',
    'presentation',
    NULL,
    ARRAY['artificial intelligence', 'machine learning', 'rag', 'llm'],
    'intermediate',
    45,
    0.95,
    'presentations/rag-introduction.pptx',
    'presentations'
  ),
  (
    'RAG Implementation Tutorial',
    'Step-by-step video tutorial showing how to build a RAG system using popular frameworks and vector databases.',
    'video',
    NULL,
    ARRAY['rag', 'tutorial', 'implementation', 'vector-database'],
    'intermediate',
    60,
    0.92,
    'videos/rag-tutorial.mp4',
    'videos'
  ),
  (
    'Machine Learning Fundamentals',
    'Essential concepts in machine learning including supervised, unsupervised, and reinforcement learning with practical examples.',
    'presentation',
    'https://example.com/ml-fundamentals',
    ARRAY['machine learning', 'supervised learning', 'unsupervised learning'],
    'beginner',
    30,
    0.88,
    NULL,
    NULL
  ),
  (
    'Neural Networks Deep Dive',
    'Advanced presentation on neural network architectures, backpropagation, and optimization techniques.',
    'presentation',
    'https://example.com/neural-networks',
    ARRAY['neural networks', 'deep learning', 'backpropagation'],
    'advanced',
    75,
    0.90,
    NULL,
    NULL
  ),
  (
    'REST API Best Practices',
    'Comprehensive guide to designing and implementing RESTful APIs with security, scalability, and maintainability in mind.',
    'video',
    'https://example.com/api-best-practices',
    ARRAY['api', 'rest', 'web development', 'backend'],
    'intermediate',
    50,
    0.85,
    NULL,
    NULL
  );

COMMIT;
-- STORAGE SETUP
-- =============
-- Storage Setup for Jiji Backend
-- Run this after the main schema to set up storage buckets and policies

-- ========================================
-- CREATE STORAGE BUCKETS
-- ========================================

-- Create presentations bucket
INSERT INTO storage.buckets (id, name, public) 
VALUES ('presentations', 'presentations', false)
ON CONFLICT (id) DO NOTHING;

-- Create videos bucket  
INSERT INTO storage.buckets (id, name, public) 
VALUES ('videos', 'videos', false)
ON CONFLICT (id) DO NOTHING;

-- ========================================
-- STORAGE RLS POLICIES
-- ========================================

-- Allow authenticated users to read files (with signed URLs)
CREATE POLICY "Authenticated users can read presentations" 
  ON storage.objects FOR SELECT 
  USING (bucket_id = 'presentations' AND auth.role() = 'authenticated');

CREATE POLICY "Authenticated users can read videos" 
  ON storage.objects FOR SELECT 
  USING (bucket_id = 'videos' AND auth.role() = 'authenticated');

-- Allow anonymous users to read files (for demo purposes)
-- Remove these in production for better security
CREATE POLICY "Anonymous users can read presentations" 
  ON storage.objects FOR SELECT 
  USING (bucket_id = 'presentations');

CREATE POLICY "Anonymous users can read videos" 
  ON storage.objects FOR SELECT 
  USING (bucket_id = 'videos');

-- Allow service role to manage all files
CREATE POLICY "Service role can manage presentation files" 
  ON storage.objects FOR ALL 
  USING (bucket_id = 'presentations' AND auth.role() = 'service_role');

CREATE POLICY "Service role can manage video files" 
  ON storage.objects FOR ALL 
  USING (bucket_id = 'videos' AND auth.role() = 'service_role');

-- ========================================
-- HELPER FUNCTIONS FOR STORAGE
-- ========================================

-- Function to get file info
CREATE OR REPLACE FUNCTION get_file_info(bucket_name TEXT, file_path TEXT)
RETURNS TABLE(
  name TEXT,
  size BIGINT,
  mime_type TEXT,
  updated_at TIMESTAMP WITH TIME ZONE
) AS $$
BEGIN
  RETURN QUERY 
  SELECT 
    o.name,
    o.metadata->>'size' AS size,
    o.metadata->>'mimetype' AS mime_type,
    o.updated_at
  FROM storage.objects o
  WHERE o.bucket_id = bucket_name AND o.name = file_path;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMIT;
-- SAMPLE DATA (OPTIONAL)
-- ======================
-- Additional seed data for Jiji Backend development and testing
-- Run this after the main schema.sql for more comprehensive test data

-- ========================================
-- ADDITIONAL SAMPLE RESOURCES
-- ========================================

INSERT INTO resources (title, description, type, url, topics, difficulty, duration, relevance_score, metadata) VALUES
  (
    'Advanced Vector Databases',
    'Deep dive into vector database architectures, indexing strategies, and optimization techniques for large-scale similarity search.',
    'presentation',
    'https://example.com/vector-databases',
    ARRAY['vector-database', 'similarity-search', 'embeddings', 'indexing'],
    'advanced',
    90,
    0.87,
    '{"author": "Dr. Jane Smith", "university": "Tech University", "slides": 120}'
  ),
  (
    'Building Production RAG Systems',
    'Practical guide to deploying RAG systems at scale with considerations for latency, accuracy, and cost optimization.',
    'video',
    'https://example.com/production-rag',
    ARRAY['rag', 'production', 'scalability', 'optimization'],
    'advanced',
    75,
    0.93,
    '{"speaker": "John Doe", "conference": "AI Summit 2024", "views": 15000}'
  ),
  (
    'Prompt Engineering Masterclass', 
    'Comprehensive course on crafting effective prompts for large language models, including techniques for different use cases.',
    'presentation',
    'https://example.com/prompt-engineering',
    ARRAY['prompt-engineering', 'llm', 'ai', 'natural-language-processing'],
    'intermediate',
    40,
    0.89,
    '{"exercises": 25, "examples": 50}'
  ),
  (
    'Introduction to Transformers',
    'Beginner-friendly explanation of transformer architecture, attention mechanisms, and their applications in NLP.',
    'video',
    'https://example.com/transformers-intro',
    ARRAY['transformers', 'attention', 'nlp', 'deep-learning'],
    'beginner',
    35,
    0.91,
    '{"animated": true, "transcript": true, "subtitles": ["en", "es", "fr"]}'
  ),
  (
    'Database Design for AI Applications',
    'Best practices for designing databases that support AI and ML workloads, including data pipelines and feature stores.',
    'presentation', 
    'https://example.com/ai-database-design',
    ARRAY['database', 'ai', 'data-pipeline', 'feature-store'],
    'intermediate',
    55,
    0.84,
    '{"case_studies": 3, "architectures": 5}'
  ),
  (
    'Microservices with Node.js',
    'Building scalable microservices architecture using Node.js, Express, and modern deployment practices.',
    'video',
    'https://example.com/nodejs-microservices',
    ARRAY['nodejs', 'microservices', 'architecture', 'scalability'],
    'intermediate',
    80,
    0.86,
    '{"github_repo": "https://github.com/example/microservices", "docker": true}'
  ),
  (
    'API Security Best Practices',
    'Essential security measures for REST APIs including authentication, authorization, rate limiting, and data validation.',
    'presentation',
    'https://example.com/api-security',
    ARRAY['api', 'security', 'authentication', 'authorization'],
    'intermediate',
    45,
    0.88,
    '{"checklists": 3, "security_tools": 10}'
  ),
  (
    'Cloud Architecture Fundamentals',
    'Introduction to cloud computing concepts, service models, and architecture patterns for modern applications.',
    'video',
    'https://example.com/cloud-fundamentals',
    ARRAY['cloud', 'aws', 'architecture', 'scalability'],
    'beginner',
    60,
    0.82,
    '{"platforms": ["AWS", "Azure", "GCP"], "certification_prep": true}'
  );

-- ========================================
-- SAMPLE PROFILES
-- ========================================

-- Note: In a real application, profiles are created when users sign up
-- This is just for testing purposes with mock data

/*
INSERT INTO profiles (id, email, full_name, preferences) VALUES
  (
    'mock-user-id-1'::UUID,
    'alice@example.com',
    'Alice Johnson',
    '{
      "language": "en",
      "theme": "dark",
      "responseLength": "detailed",
      "includeResources": true,
      "preferredTopics": ["machine-learning", "ai"]
    }'
  ),
  (
    'mock-user-id-2'::UUID, 
    'bob@example.com',
    'Bob Smith',
    '{
      "language": "en",
      "theme": "light", 
      "responseLength": "medium",
      "includeResources": true,
      "preferredTopics": ["web-development", "api"]
    }'
  );
*/

-- ========================================
-- SAMPLE QUERIES
-- ========================================

-- Note: These would normally be created by the API when users submit queries
-- Uncomment and modify UUIDs to match actual user IDs for testing

/*
INSERT INTO queries (user_id, query_text, response, metadata) VALUES
  (
    'mock-user-id-1'::UUID,
    'How does RAG work?',
    '{
      "answer": "Retrieval-Augmented Generation (RAG) combines retrieval systems with generative models...",
      "confidence": 0.92,
      "resources": [],
      "metadata": {"processingTimeMs": 1250, "model": "jiji-mock-ai-v1"}
    }',
    '{"topics": ["rag", "ai"], "resourceCount": 2, "confidence": 0.92}'
  ),
  (
    'mock-user-id-2'::UUID,
    'Best practices for API design',
    '{
      "answer": "REST API best practices include using proper HTTP methods, status codes...",
      "confidence": 0.89,
      "resources": [],
      "metadata": {"processingTimeMs": 980, "model": "jiji-mock-ai-v1"}
    }',
    '{"topics": ["api", "rest"], "resourceCount": 1, "confidence": 0.89}'
  );
*/

-- ========================================
-- UPDATE RESOURCE STATISTICS
-- ========================================

-- Add some realistic access counts to resources
UPDATE resources SET 
  access_count = FLOOR(RANDOM() * 1000 + 10),
  updated_at = NOW() - (RANDOM() * INTERVAL '30 days')
WHERE is_active = true;

-- ========================================
-- CREATE MATERIALIZED VIEW FOR ANALYTICS
-- ========================================

-- View for popular topics (useful for analytics dashboard)
CREATE OR REPLACE VIEW popular_topics AS
SELECT 
  topic,
  COUNT(*) as resource_count,
  AVG(relevance_score) as avg_relevance,
  SUM(access_count) as total_accesses
FROM (
  SELECT UNNEST(topics) as topic, relevance_score, access_count
  FROM resources 
  WHERE is_active = true
) t
GROUP BY topic
ORDER BY resource_count DESC, total_accesses DESC;

-- View for resource statistics
CREATE OR REPLACE VIEW resource_stats AS
SELECT 
  type,
  COUNT(*) as total_count,
  COUNT(*) FILTER (WHERE is_active) as active_count,
  AVG(relevance_score) as avg_relevance,
  AVG(access_count) as avg_accesses,
  MIN(created_at) as oldest_resource,
  MAX(created_at) as newest_resource
FROM resources
GROUP BY type
ORDER BY active_count DESC;

COMMIT;