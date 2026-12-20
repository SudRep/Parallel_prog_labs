#!/bin/bash
#SBATCH --job-name=CUDA_Lab4
#SBATCH --partition=batch
#SBATCH --gres=gpu:1
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --time=0:10:00
#SBATCH --output=cuda_lab4_%j.out
#SBATCH --error=cuda_lab4_%j.err

cd $SLURM_SUBMIT_DIR

module load cuda/8.0

nvcc LAB4CUDA.cu -o cuda_matmul -O3 -std=c++11
./cuda_matmul
