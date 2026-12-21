"""add_app_releases"""
from alembic import op
import sqlalchemy as sa

revision = '7d836f3caa8a'
down_revision = 'db50ae8a0063'
branch_labels = None
depends_on = None
def upgrade():
    op.create_table(
        'app_releases',
        sa.Column('id', sa.String(length=36), nullable=False),
        sa.Column('platform', sa.String(length=30), server_default='android', nullable=False),
        sa.Column('version_code', sa.Integer(), nullable=False),
        sa.Column('version_name', sa.String(length=40), nullable=False),
        sa.Column('min_supported_version_code', sa.Integer(), server_default='1', nullable=False),
        sa.Column('is_mandatory', sa.Boolean(), server_default=sa.text('true'), nullable=False),
        sa.Column('download_url', sa.Text(), nullable=False),
        sa.Column('release_notes', sa.Text(), nullable=True),
        sa.Column('published_by_email', sa.String(length=320), nullable=True),
        sa.Column('is_active', sa.Boolean(), server_default=sa.text('true'), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index(op.f('ix_app_releases_platform'), 'app_releases', ['platform'], unique=False)
    op.create_index(op.f('ix_app_releases_version_code'), 'app_releases', ['version_code'], unique=False)


def downgrade():
    op.drop_index(op.f('ix_app_releases_version_code'), table_name='app_releases')
    op.drop_index(op.f('ix_app_releases_platform'), table_name='app_releases')
    op.drop_table('app_releases')
