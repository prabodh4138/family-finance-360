"""allow_multiple_households_per_owner"""
from alembic import op
import sqlalchemy as sa

revision = 'db50ae8a0063'
down_revision = 'be0d83f3119f'
branch_labels = None
depends_on = None
def upgrade():
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    for uc in inspector.get_unique_constraints('households'):
        if uc.get('column_names') == ['owner_id'] and uc.get('name'):
            op.drop_constraint(uc['name'], 'households', type_='unique')
    existing_indexes = {idx['name'] for idx in inspector.get_indexes('households')}
    if 'ix_households_owner_id' not in existing_indexes:
        op.create_index('ix_households_owner_id', 'households', ['owner_id'], unique=False)


def downgrade():
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    existing_indexes = {idx['name'] for idx in inspector.get_indexes('households')}
    if 'ix_households_owner_id' in existing_indexes:
        op.drop_index('ix_households_owner_id', table_name='households')
    op.create_unique_constraint('households_owner_id_key', 'households', ['owner_id'])
